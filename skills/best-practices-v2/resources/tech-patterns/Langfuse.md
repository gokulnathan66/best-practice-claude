# Langfuse Integration Notes

## Packages

```
# v3 (legacy)
langfuse>=3.3.4,<4.0.0

# v4+ (current — use this)
langfuse>=4.0.6
```

---

## LangGraph + Langfuse (graph-level, v3 pattern)

Attach the handler once at the compiled graph level — propagates through all nodes automatically.

```python
from langfuse.langchain import CallbackHandler

langfuse_handler = None
if LANGFUSE_ENABLED and LANGFUSE_PUBLIC_KEY and LANGFUSE_SECRET_KEY:
    os.environ.setdefault("LANGFUSE_PUBLIC_KEY", LANGFUSE_PUBLIC_KEY)
    os.environ.setdefault("LANGFUSE_SECRET_KEY", LANGFUSE_SECRET_KEY)
    os.environ.setdefault("LANGFUSE_HOST", LANGFUSE_HOST)
    langfuse_handler = CallbackHandler()

if langfuse_handler:
    graph = builder.compile(checkpointer=checkpointer).with_config({
        "callbacks": [langfuse_handler]
    })
```

---

## Tracing Agent Tool Calls Inside `@observe()` (v4 pattern)

**Problem:** `@observe()` wraps a node as a span, but tool calls made by a LangChain agent inside that node are NOT automatically captured as child spans.

**Solution:** Instantiate `CallbackHandler()` directly inside the `@observe()` decorated function. Per v4 docs, it automatically inherits the current trace context and nests all agent steps (LLM call → tool call → LLM call) as child observations under the parent span.

```python
from langfuse import observe
from langfuse.langchain import CallbackHandler

@observe()
def tools_node(state):
    langfuse_handler = CallbackHandler()  # inherits current trace context automatically

    result = agent.invoke(
        {"messages": [{"role": "user", "content": state["user_query"]}]},
        config={"callbacks": [langfuse_handler]}
    )
    return result
```

> **Note:** `langfuse_context.get_current_langchain_handler()` is **not** in the v4 docs — do not use it. Instantiate `CallbackHandler()` directly instead.

### With `propagate_attributes` (to attach session/user metadata)

```python
from langfuse import observe, propagate_attributes
from langfuse.langchain import CallbackHandler

@observe()
def tools_node(state):
    with propagate_attributes(session_id=state["session_id"]):
        langfuse_handler = CallbackHandler()
        result = agent.invoke(
            {"messages": [{"role": "user", "content": state["user_query"]}]},
            config={"callbacks": [langfuse_handler]}
        )
    return result
```

### Nesting under a manual span (without `@observe`)

```python
from langfuse import get_client
from langfuse.langchain import CallbackHandler

langfuse = get_client()

with langfuse.start_as_current_observation(as_type="span", name="tools-step") as span:
    langfuse_handler = CallbackHandler()
    result = agent.invoke(
        {"messages": [...]},
        config={"callbacks": [langfuse_handler]}
    )
```

---

## Environment Variables

```env
LANGFUSE_ENABLED=true
LANGFUSE_PUBLIC_KEY=pk-lf-...
LANGFUSE_SECRET_KEY=sk-lf-...
LANGFUSE_HOST=https://us.cloud.langfuse.com
```

---

## Key Patterns

- Import: `from langfuse.langchain import CallbackHandler` — correct for both v3 and v4
- In v4, instantiate `CallbackHandler()` inside the `@observe()` function — it auto-inherits trace context
- Do **not** use `langfuse_context.get_current_langchain_handler()` — removed/absent in v4 docs
- Always pass the handler via `config={"callbacks": [langfuse_handler]}` on `agent.invoke()`
- `setdefault` not `os.environ[key] = value` — don't override keys already set by K8s
- Wrap the entire init in try/except — a bad Langfuse key should not crash the app
