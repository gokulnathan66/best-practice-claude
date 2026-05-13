# FastAPI Production Patterns

## What This Is

Production-ready patterns for building FastAPI services that integrate with databases, external APIs, and background services. The problem is that naive FastAPI apps initialize connections at import time, hardcode CORS origins, and expose no meaningful health signals — all of which cause silent failures in Kubernetes and multi-environment deployments.

---

## The Pattern

### 1. Lifespan for Resource Initialization (Not `@app.on_event`)

Use the `asynccontextmanager` lifespan pattern, not the deprecated `on_event`. Everything that needs to be initialized once at startup and cleaned up at shutdown goes here.

```python
from contextlib import asynccontextmanager
from fastapi import FastAPI

@asynccontextmanager
async def lifespan(app: FastAPI):
    # STARTUP: order matters — DB first, then external services
    db_pool = await init_db_pool()
    app.state.db_pool = db_pool

    # Start non-blocking background discovery
    asyncio.create_task(discover_external_tools())

    # Warm up caches — catch failures, don't crash
    try:
        await warmup_config_cache()
    except Exception as e:
        logger.warning(f"Cache warmup failed: {e}. Using fallbacks.")

    yield  # app is running

    # SHUTDOWN: reverse order from startup
    await stop_background_tasks()
    await db_pool.close()

app = FastAPI(lifespan=lifespan)
```

**Key rule:** every startup step must either succeed or fall back gracefully with a warning — never let a non-critical service prevent the app from starting.

---

### 2. CORS from Environment Variable

Never hardcode origins. Kubernetes sets CORS via Helm `values.yaml` → environment variable.

```python
cors_env = os.getenv("CORS_ALLOWED_ORIGINS", "")

if cors_env:
    origins = [o.strip() for o in cors_env.split(",") if o.strip()]
    if "*" in origins:
        # Wildcard cannot coexist with allow_credentials=True (browser security)
        app.add_middleware(CORSMiddleware, allow_origins=["*"],
                           allow_credentials=False, allow_methods=["*"], allow_headers=["*"])
    else:
        app.add_middleware(CORSMiddleware, allow_origins=origins,
                           allow_credentials=True, allow_methods=["*"], allow_headers=["*"])
else:
    # Dev fallback — explicit localhost origins, not wildcard
    app.add_middleware(CORSMiddleware,
                       allow_origins=["http://localhost:3000", "http://localhost:5173",
                                      "http://127.0.0.1:3000", "http://127.0.0.1:5173"],
                       allow_credentials=True, allow_methods=["*"], allow_headers=["*"])
```

---

### 3. Three-Tier Health Check (healthy / degraded / unhealthy)

K8s liveness probes only care about exit code. Return `200` even for degraded so the pod isn't killed unnecessarily — only return `503` for truly broken state.

```python
@app.get("/health")
async def health(request: Request):
    status = {"status": "healthy", "components": {}}

    # Check each dependency and accumulate status
    db_ok = await check_db_pool(request.app.state.db_pool)
    status["components"]["database"] = "healthy" if db_ok else "degraded"
    if not db_ok:
        status["status"] = "degraded"  # Still returns 200 — app can serve requests

    mcp_ok = check_mcp_service()
    status["components"]["mcp"] = "healthy" if mcp_ok else "unhealthy"
    if not mcp_ok and MCP_IS_CRITICAL:
        status["status"] = "unhealthy"  # Returns 503 — K8s will restart pod

    http_code = 503 if status["status"] == "unhealthy" else 200
    return JSONResponse(content=status, status_code=http_code)
```

**Why three tiers:** "degraded" lets you serve requests with reduced functionality (e.g., using cached data) while alerting ops. "unhealthy" triggers a K8s pod restart. Collapsing these two into one means either too many restarts or blind degradation.

---

### 4. Prometheus Auto-Instrumentation

Add before route definitions so all requests are captured.

```python
from prometheus_fastapi_instrumentator import Instrumentator

instrumentator = Instrumentator(
    should_group_status_codes=False,
    should_ignore_untemplated=True,
    should_instrument_requests_inprogress=True,
    excluded_handlers=["/metrics", "/health"],  # Don't track health checks
)
instrumentator.instrument(app).expose(app, endpoint="/metrics")
```

---

### 5. app.state for Shared Resources

Use `request.app.state` in route handlers — not module-level globals — to access resources initialized in lifespan. Module globals work until you run with multiple workers or need to test.

```python
@app.post("/chat")
async def chat(request: Request, body: ChatRequest):
    pool = request.app.state.db_pool  # Set in lifespan, safe for concurrent workers
    async with pool.connection() as conn:
        ...
```

---

### 6. Conditional Optional Dependencies (Don't crash on missing)

```python
try:
    from langgraph.checkpoint.postgres.aio import AsyncPostgresSaver
    POSTGRES_AVAILABLE = True
except ImportError as e:
    logging.warning(f"PostgreSQL packages not available: {e}")
    AsyncPostgresSaver = None
    POSTGRES_AVAILABLE = False
```

Check the flag before use — never call `AsyncPostgresSaver(...)` without confirming it's not `None`.

---

## Why This Way

The naive approach puts `db.connect()` at module level — this runs at import time, before env vars from Kubernetes secrets are loaded. It also means test imports blow up. The lifespan pattern ensures connections are created only when the server actually starts.

The three-tier health check matters because a pod serving degraded results is better than being restarted in a loop during an upstream outage.

---

## Anti-Patterns Avoided

- **`@app.on_event("startup")`**: Deprecated in FastAPI 0.95+. Also lacks cleanup path.
- **Module-level `db = create_engine(DATABASE_URL)`**: Runs before env vars are available in containers.
- **Wildcard CORS with `allow_credentials=True`**: Browsers reject this combination (CORS spec violation).
- **Returning `200` for both healthy and unhealthy**: K8s can't distinguish — either the pod runs forever broken, or you use a sidecar that's just guessing.
- **Hardcoded localhost CORS in production**: Leaked dev config leads to security audit findings.

---

## Replicate This Checklist

- [ ] Replace `@app.on_event` with `@asynccontextmanager async def lifespan(app):`
- [ ] Store all shared resources on `app.state` inside lifespan
- [ ] Wrap every lifespan startup step in `try/except` with a fallback or logged warning
- [ ] Read `CORS_ALLOWED_ORIGINS` from env; split on comma; handle wildcard vs specific origins separately
- [ ] Implement `/health` returning `200` (healthy/degraded) or `503` (unhealthy)
- [ ] Add `Instrumentator(...).instrument(app).expose(app)` immediately after app creation
- [ ] Exclude `/health` and `/metrics` from Instrumentator `excluded_handlers`
- [ ] In route handlers, access resources via `request.app.state.X`, not module globals
- [ ] Wrap optional dependency imports in try/except and check the flag before use
