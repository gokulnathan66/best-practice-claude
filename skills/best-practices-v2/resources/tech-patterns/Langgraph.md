# LangGraph Production Notes

See the full pattern file: [[LangGraph-Agent-Architecture]]

## Quick Reference

### Per-Request Checkpointer (Critical for Production)
```python
async with pool.connection() as conn:
    checkpointer = AsyncPostgresSaver(conn)
    graph = create_agent_graph(checkpointer)
    result = await graph.ainvoke(state, config={"configurable": {"thread_id": session_id}})
```
Never share a single `AsyncPostgresSaver` across concurrent requests.

### Setup Tables Once at Startup
```python
async with pool.connection() as conn:
    await conn.set_autocommit(True)
    await AsyncPostgresSaver(conn).setup()
    await conn.set_autocommit(False)
```

### Conversation Summarization
```python
# Use RemoveMessage to delete old messages from checkpointed state
from langchain_core.messages import RemoveMessage
return {"messages": [RemoveMessage(id=m.id) for m in old_messages]}
```

### Langfuse Integration
```python
compiled = builder.compile(checkpointer=checkpointer)
if langfuse_handler:
    compiled = compiled.with_config({"callbacks": [langfuse_handler]})
```

### Key Packages
```
langgraph>=1.0.0
langgraph-checkpoint-postgres>=2.0.23
psycopg>=3.2.0
psycopg-pool>=3.2.0
```
