# Performance and Scalability

Performance guides stress: profile first, then optimize hot paths using better algorithms, data structures, and concurrency where appropriate.

---

## Performance Optimization

**Key rules:**

- **Always profile first**: `cProfile`, `line_profiler`, and realistic datasets.
- Prefer **appropriate data structures** (e.g. sets for membership checks, `deque` for queues).
- Avoid unnecessary object allocations in tight loops; reuse objects where possible.

---

## Concurrency and Async/Sync Boundaries

Modern Python backends are often a mix of sync and async code; how you structure the boundary matters for performance and complexity.

**Guidelines:**

- Pick a *primary* model per service:
  - I/O-heavy HTTP API → async (FastAPI/Starlette) with `async` DB drivers where possible.
  - Simpler/CPU-bound batch/CLI services → sync, possibly with `multiprocessing` or native extensions.
- Do not sprinkle `async` deep into your domain: make the domain and use-cases *mostly synchronous*; adapters manage async I/O and call into sync core or vice-versa via bridges.

**For I/O-bound work**: `asyncio`, `threading`, or `concurrent.futures.ThreadPoolExecutor`.
**For CPU-bound work**: `multiprocessing` or offload to native extensions; be mindful of GIL.

Example pattern: async HTTP adapter, sync use case:

```python
# interfaces/api/routes_orders.py
from fastapi import APIRouter
from app.use_cases.create_order import CreateOrderCommand, CreateOrderHandler

router = APIRouter()
handler = CreateOrderHandler(...)  # injected at startup

@router.post("/orders")
async def create_order(cmd: CreateOrderCommand):
    # async edge, sync core
    order = handler.handle(cmd)
    return {"id": order.id}
```

If you must call blocking I/O in async handlers, offload via `run_in_executor` to avoid blocking the event loop.

Example using `asyncio` for I/O-bound tasks:

```python
import asyncio
import httpx


async def fetch(url: str) -> str:
    async with httpx.AsyncClient() as client:
        resp = await client.get(url, timeout=5)
        resp.raise_for_status()
        return resp.text


async def fetch_all(urls: list[str]) -> list[str]:
    return await asyncio.gather(*(fetch(u) for u in urls))
```

---

## Background Jobs, Queues, and Scheduled Tasks

Most production systems need background processing for heavy or latency-tolerant work.

**Guidance:**

- Use a task queue (Celery, RQ, Dramatiq) to offload: email notifications, report generation, long-running computations.
- Treat workers as another "interface" layer calling into your use cases, not as a separate domain.
- For scheduled tasks, use cron-like schedulers (Celery Beat, APScheduler, or platform-specific schedulers).

Example Celery task calling a use case:

```python
# app/interfaces/tasks/send_receipt.py
from celery import shared_task
from app.use_cases.send_receipt import SendReceiptCommand, SendReceiptHandler


@shared_task
def send_receipt_task(order_id: str) -> None:
    handler = SendReceiptHandler(...)  # injected via container in real app
    handler.handle(SendReceiptCommand(order_id=order_id))
```

Your guide shows that HTTP API, CLI commands, and background tasks all orchestrate the same use cases.

---

## Caching Strategy (Per-layer, Not Ad-hoc)

Caching is crucial for performance but must be deliberate.

**Layers of caching:**

- **Application-level**: Cache expensive domain queries (e.g., product catalog) in Redis with TTL.
- **HTTP-level**: ETags, `Last-Modified`, `Cache-Control` headers for GET endpoints that serve static or slowly-changing data.
- **Database-level**: Prepared statements, query result caching if supported, good indexing.

**Patterns:**

- Only cache data that can be safely stale for a defined TTL.
- Always handle cache failures gracefully (fallback to source).
- Explicitly invalidate or publish events when underlying data changes, if you need stronger consistency.

Simple app-level cache using Redis:

```python
def get_product(product_id: str) -> Product:
    key = f"product:{product_id}"
    if cached := redis_client.get(key):
        return Product.from_json(cached)
    product = product_repo.get(product_id)
    redis_client.setex(key, 300, product.to_json())  # 5 min TTL
    return product
```

---

## Feature Flags and Gradual Delivery

Feature flags let you ship code continuously and *enable* behavior at runtime, pairing well with trunk-based development.

**Best practices:**

- Use **clear, descriptive names**: `checkout_new_pricing`, not `flag_1`.
- Keep flags **short-lived**; clean them up once the feature is fully rolled out to avoid "flag debt".
- Distinguish **types of flags**:
  - Short-term release/experiment flags.
  - Long-term kill-switch or safety flags (fewer and more heavily managed).
- Centralize flag logic and usage; avoid sprinkling `if flag:` all over the domain—gate at edges (controllers, handlers).

Simple Python feature flag example (no SaaS tool):

```python
# app/feature_flags.py
from enum import Enum


class Flag(str, Enum):
    NEW_PRICING = "new_pricing"
    USE_CACHE = "use_cache"


_enabled_flags: set[Flag] = set()


def enable(flag: Flag) -> None:
    _enabled_flags.add(flag)


def disable(flag: Flag) -> None:
    _enabled_flags.discard(flag)


def is_enabled(flag: Flag) -> bool:
    return flag in _enabled_flags
```

Usage at the interface layer:

```python
from app.feature_flags import Flag, is_enabled
from app.use_cases.checkout import CheckoutService, NewPricingService


def checkout(order_id: str) -> None:
    pricing_service = (
        NewPricingService()
        if is_enabled(Flag.NEW_PRICING)
        else CheckoutService()
    )
    ...
```

In a real system you'd pull flag states from a remote service or config at startup or per request, but the principle is the same.

---

## Experimentation and A/B Testing

Beyond feature flags, some teams embed **experiment frameworks**:

- Define experiments in a config store (ID, name, buckets, rollout %).
- Use a deterministic bucketing algorithm on user ID to assign variants.
- Log assignments and outcomes (metrics) to analyze lift.

In code, keep experiment influence at the *edges* (controllers/handlers) selecting between strategies; the domain stays agnostic of the experiment itself.

---

## CLI Tools and Operational UX

Expose **CLI commands** for operational tasks (backfills, one-off scripts, maintenance) rather than ad-hoc scripts.

- Use `argparse`, `click`, or `typer` to build a standardized CLI that calls your use cases.
- Group commands logically: `orders.backfill`, `users.deactivate-dormant`, etc.

Example Typer CLI:

```python
# src/app/cli/__main__.py
import typer
from app.bootstrap import build_create_order_handler
from app.use_cases.create_order import CreateOrderCommand

app = typer.Typer()


@app.command()
def create_order(user_id: int, amount: float) -> None:
    handler = build_create_order_handler()
    order = handler.handle(CreateOrderCommand(user_id=user_id, amount=amount))
    typer.echo(f"Created order {order.id}")


if __name__ == "__main__":
    app()
```

This reuses the same application layer as your HTTP API and background workers.
