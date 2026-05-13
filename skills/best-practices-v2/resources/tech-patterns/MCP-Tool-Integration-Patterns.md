# MCP Tool Integration Patterns (LangChain / LangGraph)

## What This Is

Patterns for integrating Model Context Protocol (MCP) tools into a LangGraph agent with: non-blocking background discovery, TTL-based cache refresh, server-side tool filtering/blocking, automatic parameter injection (hiding context values from the LLM schema), and health tracking that drives K8s liveness probes. The naive pattern blocks startup and crashes if the MCP server is temporarily unavailable.

---

## The Pattern

### 1. Non-Blocking Background Discovery

Discovering tools from an MCP server can take 2-10 seconds. Don't block the FastAPI startup. Launch as a background task and return empty tools until discovery completes.

```python
class MCPClientManager:
    _client = None
    _tools: Optional[list] = None
    _original_tools: Optional[list] = None
    _discovery_task: Optional[asyncio.Task] = None
    _initialization_started: bool = False
    _initialization_lock = asyncio.Lock()

    @classmethod
    async def start_discovery(cls):
        """Call from lifespan. Does not block."""
        if cls._initialization_started:
            return
        cls._initialization_started = True
        cls._discovery_task = asyncio.create_task(cls._discover_tools_async())

    @classmethod
    async def get_tools(cls) -> list:
        """Returns cached tools immediately. Non-blocking."""
        if cls._tools is not None:
            return cls._tools

        if cls._discovery_task is not None:
            if cls._discovery_task.done():
                return cls._tools or []
            # Discovery still running — return empty (caller retries next request)
            return []

        # Fallback: start discovery now if missed
        await cls._discover_tools_async()
        return cls._tools or []
```

**Why return empty instead of blocking:** A pod that takes 10+ seconds to start up gets killed by K8s readiness probes. Return empty tools and let the first few requests retry — the latency is better than pod restarts.

---

### 2. TTL-Based Cache Refresh

MCP servers can add/remove tools. Refresh the tool list periodically without blocking callers.

```python
_tools_last_refreshed: float = 0.0
_tools_refresh_lock = asyncio.Lock()
TTL_SECONDS = 300  # 5 minutes

@classmethod
async def get_tools(cls) -> list:
    # Trigger background refresh if stale (non-blocking)
    if cls._tools is not None and cls._tools_last_refreshed > 0:
        age = time.time() - cls._tools_last_refreshed
        if age > TTL_SECONDS:
            asyncio.create_task(cls._ttl_refresh())  # Don't await

    if cls._tools is not None:
        return cls._tools
    ...

@classmethod
async def _ttl_refresh(cls):
    if cls._tools_refresh_lock.locked():
        return  # Refresh already in progress
    async with cls._tools_refresh_lock:
        cls._client = None  # Force fresh connection
        await cls._discover_tools_async()
```

---

### 3. Tool Filtering (Blocking Specific Tools)

Some tools from the MCP server should never be exposed to the LLM (e.g., admin tools, PII-returning tools). Block by name at discovery time.

```python
BLOCKED_TOOLS = {"get_customer_details", "get_active_orders"}  # From env var

@classmethod
async def _filter_tools(cls, tools: list) -> list:
    if not TOOL_FILTERING_ENABLED:
        return tools

    filtered = [t for t in tools if getattr(t, 'name', None) not in BLOCKED_TOOLS]
    logger.info(f"Tool filtering: {len(tools)} → {len(filtered)} tools")
    return filtered
```

Expose the blocked list via `/tools/blocked` for debugging. Expose original unfiltered list via `/tools/original` for admin.

---

### 4. Parameter Injection (Hide Context from LLM Schema)

Some tool parameters should be auto-filled from request context (session_id, shipment_id) — not supplied by the LLM. Wrap the tool in a proxy that hides these parameters from the schema and injects them at call time.

```python
import contextvars

# Per-coroutine context (safe for concurrent async requests)
_request_ctx: contextvars.ContextVar[dict] = contextvars.ContextVar("mcp_req_ctx", default={})

class TransformedClientTool:
    """Hides specified args from LLM schema; injects them from request context at call time."""

    def __init__(self, inner, name, description, hidden_map: dict[str, str],
                 exposed_schema: Optional[type] = None):
        self._inner = inner
        self.name = name
        self.description = description
        self._hidden_map = hidden_map   # {"session_id": "session_id", "shipment_id": "shipment_id"}
        self.args_schema = exposed_schema   # Reduced schema without hidden fields

    async def ainvoke(self, arguments: dict) -> Any:
        merged = self._inject_context(arguments)
        return await self._inner.ainvoke(merged)

    def _inject_context(self, args: dict) -> dict:
        # Remove any LLM-supplied hidden params (prevent override)
        safe = {k: v for k, v in args.items() if k not in self._hidden_map}
        ctx = _request_ctx.get() or {}

        for param, ctx_key in self._hidden_map.items():
            if ctx_key not in ctx:
                raise ValueError(f"Missing context key '{ctx_key}' for param '{param}'")
            safe[param] = ctx[ctx_key]

        return safe

# Set context at request entry point
async def set_request_context(ctx: dict):
    _request_ctx.set(ctx)   # contextvars are per-coroutine, not global

# Clear after request
async def clear_request_context():
    _request_ctx.set({})
```

**Tool transformation configuration (declarative):**
```python
PARAM_INJECTION_MAP = {
    "get_order_details": {"shipment_id": "shipment_id", "session_id": "session_id"},
    "get_payment_status": {"shipment_id": "shipment_id", "session_id": "session_id"},
    "action_validation": {"shipment_id": "shipment_id", "session_id": "session_id"},
}
```

**Why `contextvars.ContextVar`:** asyncio tasks and coroutines share event loop state. `ContextVar` provides per-coroutine isolation — concurrent requests each see their own context without locks.

---

### 5. Reduced Pydantic Schema for Exposed Tools

After hiding parameters, regenerate the args_schema so the LLM doesn't see (or try to fill) hidden fields:

```python
from pydantic import BaseModel, create_model

def create_exposed_schema(original_schema: type, hidden_keys: set[str]) -> Optional[type]:
    if not (hasattr(original_schema, 'model_fields') and issubclass(original_schema, BaseModel)):
        return None

    fields = {
        name: (info.annotation, info.default if info.default is not None else ...)
        for name, info in original_schema.model_fields.items()
        if name not in hidden_keys
    }

    if not fields:
        return None
    return create_model(f"{original_schema.__name__}Exposed", **fields)
```

---

### 6. Health Tracking with Failure Threshold

Track consecutive MCP failures. After N failures, mark as unhealthy — this drives K8s liveness probes.

```python
class MCPClientManager:
    _healthy: bool = True
    _consecutive_failures: int = 0
    _last_failure_reason: str = ""
    FAILURE_THRESHOLD = 3

    @classmethod
    def _record_failure(cls, reason: str):
        cls._consecutive_failures += 1
        cls._last_failure_reason = reason
        if cls._consecutive_failures >= cls.FAILURE_THRESHOLD:
            cls._healthy = False
            logger.error(f"MCP UNHEALTHY after {cls._consecutive_failures} failures: {reason}")

    @classmethod
    def get_health_status(cls) -> dict:
        return {
            "status": "healthy" if cls._healthy else "unhealthy",
            "healthy": cls._healthy,
            "tool_count": len(cls._tools) if cls._tools else 0,
            "consecutive_failures": cls._consecutive_failures,
            "last_failure_reason": cls._last_failure_reason or None,
            "cache_age_seconds": time.time() - cls._tools_last_refreshed if cls._tools_last_refreshed > 0 else None,
        }
```

In `/health`: if `MCPClientManager.is_healthy()` is False and MCP is configured as critical, return `503`. K8s restarts the pod, which re-runs tool discovery against the (hopefully recovered) MCP server.

---

### 7. Double-Checked Locking for Client Init

```python
@classmethod
async def get_client(cls):
    if cls._client is None:
        async with cls._initialization_lock:
            if cls._client is None:  # Check again inside lock
                cls._client = MultiServerMCPClient(settings.MCP_SERVERS)
    return cls._client
```

---

## Why This Way

The naive pattern: `tools = await mcp_client.get_tools()` called synchronously during startup. This blocks the server from starting if MCP is slow or unavailable. In a K8s environment, this means the readiness probe never passes and the pod keeps getting killed and restarted.

The background discovery + health tracking pattern keeps the pod alive and serving even when MCP is temporarily unavailable. The health endpoint triggers a restart only when MCP has been broken for N consecutive requests — not on the first blip.

---

## Anti-Patterns Avoided

- **Blocking startup on MCP tool discovery**: Pod restart loop when MCP server is slow.
- **Global/module-level `asyncio.Lock`**: Doesn't work correctly in multi-worker uvicorn (each worker has its own event loop).
- **Passing session_id/shipment_id in the LLM schema**: The LLM will hallucinate or refuse to fill them properly; use context injection instead.
- **Keeping all tools including sensitive admin tools**: Expose only what the LLM needs; blocked tools should be denied at the gateway level.
- **No TTL on tool cache**: Tool list becomes stale when MCP server is updated; rolling refresh prevents this.

---

## Replicate This Checklist

- [ ] Call `start_discovery()` from lifespan as a background task (`asyncio.create_task`)
- [ ] `get_tools()` always returns immediately — either cached tools or empty list
- [ ] Set TTL (e.g., 300s) on tool cache; trigger background refresh on stale read
- [ ] Implement tool blocking: filter by name at discovery time, not at call time
- [ ] Use `contextvars.ContextVar` for per-request context, not request-scoped globals
- [ ] Set context at route handler entry, clear in `finally` block
- [ ] Declare `PARAM_INJECTION_MAP` in config; apply at discovery time, not per-call
- [ ] After hiding parameters, regenerate `args_schema` to exclude hidden fields
- [ ] Track consecutive failures; set `_healthy = False` after threshold
- [ ] Wire `MCPClientManager.get_health_status()` into `/health` endpoint
- [ ] Use double-checked locking (`async with lock: if not cls._client:`) for client init
