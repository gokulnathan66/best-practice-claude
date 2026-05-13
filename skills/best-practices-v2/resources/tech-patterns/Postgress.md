# PostgreSQL Async Connection Pool Patterns

## What This Is

Production patterns for `psycopg3` + `psycopg-pool` in async Python services running on AWS (or any cloud with NAT gateways). The core problem: cloud NAT gateways silently drop idle TCP connections after ~350 seconds, causing `server closed the connection unexpectedly` errors at the worst possible moment. Keepalive settings and a managed pool solve this.

---

## The Pattern

### 1. AsyncConnectionPool with Keepalive

```python
from psycopg_pool import AsyncConnectionPool

pool = AsyncConnectionPool(
    conninfo=DATABASE_URL,
    min_size=1,    # Keep at least 1 connection warm
    max_size=20,   # Match POSTGRES_MAX_CONNECTIONS in pg config
    open=False,    # Open explicitly, not on construction
    kwargs={
        "keepalives": 1,             # Enable TCP keepalives
        "keepalives_idle": 30,       # First probe after 30s idle (well under 350s NAT limit)
        "keepalives_interval": 10,   # Probe every 10s thereafter
        "keepalives_count": 5,       # Drop connection after 5 failed probes
    }
)

await pool.open()
await pool.wait()   # Block until min_size connections are established
```

**Why `keepalives_idle=30`:** AWS NAT gateways drop idle connections at 350s. Probing at 30s ensures the TCP socket stays alive without excess traffic.

**Why `open=False` + explicit `await pool.open()`:** Allows the pool to be created in constructor context (sync code) and opened inside async lifespan, giving you control over the startup sequence.

---

### 2. DatabasePoolManager Class

Encapsulate pool lifecycle so routes don't need to know about psycopg internals:

```python
class DatabasePoolManager:
    def __init__(self, db_url: str):
        self.db_url = db_url
        self.pool: Optional[AsyncConnectionPool] = None
        self._is_open = False

    async def initialize(self) -> AsyncConnectionPool:
        if self.pool is not None and self._is_open:
            return self.pool

        self.pool = AsyncConnectionPool(
            conninfo=self.db_url,
            min_size=1,
            max_size=20,
            open=False,
            kwargs={
                "keepalives": 1,
                "keepalives_idle": 30,
                "keepalives_interval": 10,
                "keepalives_count": 5,
            }
        )
        await self.pool.open()
        await self.pool.wait()
        self._is_open = True
        return self.pool

    async def close(self):
        if self.pool and self._is_open:
            await self.pool.close()
            self._is_open = False

    async def health_check(self) -> dict:
        if not self._is_open:
            return {"status": "unhealthy", "error": "pool not initialized"}

        try:
            async with self.pool.connection() as conn:
                async with conn.cursor() as cur:
                    await cur.execute("SELECT 1")
                    await cur.fetchone()

            stats = self.pool.get_stats() if hasattr(self.pool, 'get_stats') else {}
            return {
                "status": "healthy",
                "pool_size": stats.get("pool_size", 0),
                "available": stats.get("available", 0),
                "waiting": stats.get("waiting", 0),
            }
        except Exception as e:
            return {"status": "unhealthy", "error": str(e)}

    @property
    def is_initialized(self) -> bool:
        return self.pool is not None and self._is_open
```

---

### 3. Per-Request Connection Pattern for LangGraph

LangGraph's `AsyncPostgresSaver` is tied to a single psycopg connection — it uses multiple cursors sequentially, not concurrently. Sharing one connection across concurrent requests causes cursor conflicts.

```python
# DON'T: share a single checkpointer across requests
checkpointer = AsyncPostgresSaver(single_conn)   # Breaks under concurrency

# DO: borrow a connection per request
async with pool.connection() as conn:
    checkpointer = AsyncPostgresSaver(conn)
    graph = create_agent_graph(checkpointer)
    result = await graph.ainvoke(state, config=config)
# Connection is returned to pool automatically when async context exits
```

---

### 4. Setup Checkpointer Tables Once at Startup

`AsyncPostgresSaver.setup()` creates the checkpoint tables if they don't exist. Run it once during lifespan, not per request.

```python
async with pool.connection() as conn:
    await conn.set_autocommit(True)   # Required for CREATE INDEX CONCURRENTLY
    saver = AsyncPostgresSaver(conn)
    try:
        await saver.setup()
    except Exception as e:
        logger.warning(f"Checkpointer setup warning (may already exist): {e}")
    finally:
        await conn.set_autocommit(False)
```

---

### 5. Retry Decorator for Connection Errors

```python
from functools import wraps

def retry_on_connection_error(max_retries: int = 3, base_delay: float = 0.5):
    def decorator(func):
        @wraps(func)
        async def wrapper(*args, **kwargs):
            last_exc = None
            for attempt in range(max_retries):
                try:
                    return await func(*args, **kwargs)
                except Exception as e:
                    err = str(e).lower()
                    is_conn_err = any(k in err for k in [
                        "connection is closed", "connection closed",
                        "connection reset", "server closed the connection",
                    ])
                    if is_conn_err:
                        last_exc = e
                        if attempt < max_retries - 1:
                            delay = base_delay * (2 ** attempt)
                            logger.warning(f"Connection error (attempt {attempt+1}): retrying in {delay}s")
                            await asyncio.sleep(delay)
                        continue
                    raise  # Non-connection errors re-raised immediately
            raise last_exc
        return wrapper
    return decorator

# Usage
@retry_on_connection_error(max_retries=3)
async def save_checkpoint(conn, state):
    ...
```

---

### 6. Prometheus Metrics for Pool Health

```python
from prometheus_client import Gauge

pool_size_gauge = Gauge('postgres_pool_size', 'Pool size', ['type'])
pool_active = Gauge('postgres_pool_active_connections', 'Active connections')
pool_available = Gauge('postgres_pool_available_connections', 'Available connections')
pool_waiting = Gauge('postgres_pool_waiting_connections', 'Waiting requests')

async def update_pool_metrics(pool: AsyncConnectionPool):
    if not hasattr(pool, 'get_stats'):
        return
    stats = pool.get_stats()
    pool_size_gauge.labels(type='current').set(stats.get('pool_size', 0))
    pool_active.set(stats.get('active', 0))
    pool_available.set(stats.get('available', 0))
    pool_waiting.set(stats.get('waiting', 0))
```

---

## Why This Way

The naive pattern is `engine = create_async_engine(URL)` (SQLAlchemy) or `pool = await asyncpg.create_pool(URL)`. Both work fine on a local network where TCP keepalives aren't needed. On AWS, the NAT gateway drops idle connections silently — the pool still thinks they're alive. The first request after 350 seconds of idle gets a broken connection with no retry.

The `keepalives_idle=30` setting sends a TCP keepalive probe every 30 seconds, which resets the NAT gateway's idle timer. The connection never goes idle long enough to be dropped.

---

## Anti-Patterns Avoided

- **No keepalive settings**: Works locally; breaks on AWS after 350s idle.
- **One `AsyncPostgresSaver` for all requests**: psycopg connections are not goroutine/coroutine-safe for concurrent cursor use.
- **`pool.open()` without `pool.wait()`**: Pool may appear open before connections are established; first request may fail.
- **Running `checkpointer.setup()` per request**: Causes repeated DDL attempts; slow and noisy.
- **`max_size` larger than PostgreSQL `max_connections`**: Causes connection exhaustion and `FATAL: too many connections` errors.

---

## Replicate This Checklist

- [ ] Install: `psycopg[binary] psycopg-pool` (psycopg3, not psycopg2)
- [ ] Set `keepalives=1, keepalives_idle=30, keepalives_interval=10, keepalives_count=5` in pool kwargs
- [ ] Set `min_size=1, max_size=N` where N ≤ PostgreSQL `max_connections - headroom`
- [ ] Use `open=False` then explicitly `await pool.open(); await pool.wait()`
- [ ] Wrap pool in a `DatabasePoolManager` class with `initialize()`, `close()`, `health_check()`
- [ ] Run `AsyncPostgresSaver.setup()` once at startup with `autocommit=True`
- [ ] In route handlers: `async with pool.connection() as conn:` — never hold connections across awaits you don't control
- [ ] Add `retry_on_connection_error` decorator to any function that runs a psycopg query
- [ ] Expose pool stats (size, available, waiting) as Prometheus Gauges
- [ ] In `/health`: run `SELECT 1` to verify pool is actually functional, not just initialized
