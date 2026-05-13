# LangGraph Agent Architecture

## What This Is

Patterns for building production LangGraph agents that handle multi-turn conversations with PostgreSQL-backed persistence, conditional routing, conversation summarization, and per-request checkpointer injection. The naive approach — a single global checkpointer — causes race conditions under concurrent load. The patterns here address that and the broader question of how to structure a graph that is both testable and observable.

---

## The Pattern

### 1. State Design with Reducers

Use `TypedDict` with explicit reducer annotations. The `add_messages` reducer handles message merging automatically — you send only the new message, and LangGraph merges it with the checkpoint.

```python
from typing import Annotated, List, Dict, Any, Optional
from typing_extensions import TypedDict
from langchain_core.messages import BaseMessage
from langgraph.graph.message import add_messages

class AgentState(TypedDict):
    messages: Annotated[List[BaseMessage], add_messages]  # Reducer handles merge
    thread_id: str
    model_response: str
    metadata: Dict[str, Any]

    # Intent routing fields
    intent_classification: str   # "greeting" | "query" | "clarification"
    routing_decision: str        # "direct" | "use_tools" | "needs_context"

    # Tool fields
    requires_tools: bool
    tool_calls: List[Dict[str, Any]]
    tool_results: List[Dict[str, Any]]

    # Context fields (propagated across nodes, not re-fetched)
    request_context: Dict[str, Any]
    faq_results: List[Dict[str, Any]]

    # Conversation lifecycle
    conversation_summary: Optional[str]
    needs_summarization: bool
    message_count: int
```

**Why TypedDict over Pydantic:** LangGraph's state reducers work with TypedDict. Using Pydantic BaseModel as state causes subtle serialization issues with checkpointers.

---

### 2. Graph Construction (Builder Pattern)

```python
from langgraph.graph import StateGraph, START, END
from langgraph.checkpoint.memory import MemorySaver

def create_agent_graph(checkpointer=None):
    builder = StateGraph(AgentState)

    # Add all nodes first
    builder.add_node("summarize_conversation", summarization_node)
    builder.add_node("route_intent",            intent_router_node)
    builder.add_node("handle_greeting",         greeting_node)
    builder.add_node("fetch_context",           context_fetcher_node)
    builder.add_node("generate_response",       response_generator_node)
    builder.add_node("clarify",                 clarification_node)

    # Entry point always checks if summarization is needed first
    builder.add_edge(START, "summarize_conversation")

    # Summarization can short-circuit or continue
    builder.add_conditional_edges(
        "summarize_conversation",
        should_apply_summarization,
        {
            "continue": "route_intent",
            "needs_context_injection": "route_intent",  # After summary is injected
        }
    )

    # Intent routing fans out
    builder.add_conditional_edges(
        "route_intent",
        route_by_intent,
        {
            "greeting":      "handle_greeting",
            "query":         "fetch_context",
            "clarification": "clarify",
            "__end__":       END,  # Blocked/rejected messages
        }
    )

    builder.add_edge("fetch_context", "generate_response")
    builder.add_edge("generate_response", END)
    builder.add_edge("handle_greeting",  END)
    builder.add_edge("clarify",          END)

    if checkpointer is None:
        checkpointer = MemorySaver()

    return builder.compile(checkpointer=checkpointer)
```

**Note:** `create_agent_graph(checkpointer=None)` accepts an injected checkpointer — this is the key to the per-request pattern below.

---

### 3. Per-Request Checkpointer (No Shared Global Checkpointer)

The global checkpointer pattern has a race condition: psycopg connections are not safe for concurrent use from multiple coroutines. The solution is to borrow a connection from the pool per request.

```python
# In lifespan: initialize pool, NOT a global checkpointer
app.state.db_pool_manager = DatabasePoolManager(db_url)
await app.state.db_pool_manager.initialize()
app.state.base_graph = create_agent_graph()  # No checkpointer at compile time

# In route handler: create checkpointer from pool connection
@app.post("/chat")
async def chat(body: ChatRequest, request: Request):
    pool_manager = request.app.state.db_pool_manager

    if pool_manager:
        from langgraph.checkpoint.postgres.aio import AsyncPostgresSaver
        async with pool_manager.pool.connection() as conn:
            checkpointer = AsyncPostgresSaver(conn)
            graph = create_agent_graph(checkpointer)  # Fresh graph per request
            result = await graph.ainvoke(state, config={"configurable": {"thread_id": session_id}})
    else:
        # In-memory fallback (dev/test)
        graph = request.app.state.base_graph
        result = await graph.ainvoke(state, config=...)
```

**Why this beats a shared checkpointer:** Each request gets its own connection scope. No connection leaks, no concurrent cursor conflicts. The compile overhead of `create_agent_graph(checkpointer)` is negligible — the builder doesn't re-instantiate nodes.

---

### 4. Conversation Summarization Node

Summarize long conversations before routing to prevent context window overflow. Summarization is conditional — only runs when `message_count > LIMIT`.

```python
async def summarization_node(state: AgentState) -> dict:
    messages = state.get("messages", [])
    limit = settings.CONVERSATION_MESSAGE_LIMIT  # e.g., 14
    keep_recent = settings.CONVERSATION_KEEP_RECENT  # e.g., 4

    if len(messages) <= limit:
        return {"needs_summarization": False}

    # Summarize the older messages, keep the recent ones
    messages_to_summarize = messages[:-keep_recent]
    recent_messages = messages[-keep_recent:]

    summary = await llm_summarize(messages_to_summarize)

    return {
        "messages": [RemoveMessage(id=m.id) for m in messages_to_summarize],
        "conversation_summary": summary,
        "needs_summarization": False,
        "message_count": len(recent_messages),
    }

def should_apply_summarization(state: AgentState) -> str:
    messages = state.get("messages", [])
    limit = settings.CONVERSATION_MESSAGE_LIMIT
    if len(messages) > limit:
        return "needs_context_injection"
    return "continue"
```

**Key:** Use `RemoveMessage` from `langchain_core.messages` to remove messages from state cleanly — don't re-set the messages list directly, as that bypasses the reducer.

---

### 5. Conditional Edge Functions

Edge functions must return a string matching a key in the routing dict. Keep them pure — no side effects, no async, no LLM calls.

```python
def route_by_intent(state: AgentState) -> str:
    intent = state.get("intent_classification", "unknown")
    blocked = state.get("blocked_response_message")

    if blocked:
        return "__end__"

    routes = {
        "greeting":      "greeting",
        "query":         "query",
        "clarification": "clarification",
    }
    return routes.get(intent, "query")  # Default to query
```

---

### 6. Langfuse Tracing Integration

Attach at compile time, not per-request. The handler is a LangChain callback that propagates through all nodes automatically.

```python
try:
    from langfuse.langchain import CallbackHandler
    langfuse_handler = CallbackHandler()
except Exception:
    langfuse_handler = None

def create_agent_graph(checkpointer=None):
    ...
    compiled = builder.compile(checkpointer=checkpointer)
    if langfuse_handler:
        compiled = compiled.with_config({"callbacks": [langfuse_handler]})
    return compiled
```

---

## Why This Way

The per-request checkpointer eliminates the most common production bug: concurrent requests corrupting each other's conversation state through a shared database connection. The cost is one extra `create_agent_graph()` call per request, which is fast because it only wires the compiled graph to a new checkpointer, it doesn't re-parse the graph structure.

Conversation summarization at a separate node (before routing) keeps the intent router's context window bounded and avoids having to handle summarization logic inside business nodes.

---

## Anti-Patterns Avoided

- **One global `AsyncPostgresSaver` instance**: psycopg async connections are coroutine-local — sharing one across concurrent requests causes cursor conflicts.
- **Summarizing inside response nodes**: Mixes infrastructure concerns with business logic; harder to test.
- **Inline conditional logic in edges**: Edge functions that call LLMs or do I/O create hidden latency and are hard to unit test.
- **Hardcoded `MemorySaver` in production**: Loses all conversation history on pod restart; not suitable for multi-pod deployments.
- **Not setting `__end__` in conditional edge map**: LangGraph raises if a route key is missing; always include a default or explicit `__end__` case.

---

## Replicate This Checklist

- [ ] Define state as `TypedDict` with `Annotated[List[BaseMessage], add_messages]` for messages
- [ ] Accept `checkpointer=None` in `create_agent_graph()` — always inject, never hardcode
- [ ] In lifespan: initialize `AsyncConnectionPool`, call `AsyncPostgresSaver.setup()` once to create tables
- [ ] In route handler: `async with pool.connection() as conn:` → `AsyncPostgresSaver(conn)` → `create_agent_graph(checkpointer)` → `ainvoke`
- [ ] Fallback to `MemorySaver()` when no DB is configured (dev mode)
- [ ] Add summarization as first node, gated by `should_apply_summarization` conditional edge
- [ ] Use `RemoveMessage(id=m.id)` to delete messages from checkpointed state
- [ ] Keep conditional edge functions pure — no async, no I/O
- [ ] Include `"__end__": END` in every conditional edge map for blocked/fallback cases
- [ ] Attach Langfuse handler via `compiled.with_config({"callbacks": [handler]})` at compile time
