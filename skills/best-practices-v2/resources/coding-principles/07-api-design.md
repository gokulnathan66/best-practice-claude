# API Design

Modern REST guides emphasize consistent resource design, URL versioning, and clear error contracts.

---

## Resource-Oriented URLs

- Use nouns, not verbs: `/orders`, `/orders/{id}`, `/users/{id}/orders`.
- Use plural collection names and hierarchical relationships where natural.

**HTTP verbs and semantics:**

- `GET` (safe, idempotent)
- `POST` (create/action)
- `PUT` (replace)
- `PATCH` (partial update)
- `DELETE`

---

## Versioning

- Prefer URL versioning: `/api/v1/orders`, `/api/v2/orders`.
- Keep v1 and v2 alive for 6–12 months, publish a migration guide and send deprecation headers.

---

## Pagination

Use cursor or `limit`/`offset` with metadata:

```json
{"items": [...], "next_cursor": "abc"}
```

---

## Error Responses

Use structured errors with codes:

```json
{"error": {"code": "ORDER_NOT_FOUND", "message": "Order 123 not found"}}
```

FastAPI error handling mapping domain exceptions:

```python
from fastapi import FastAPI, HTTPException
from app.domain.errors import OrderNotFound

app = FastAPI()

@app.get("/orders/{order_id}")
def get_order(order_id: int):
    try:
        order = get_order_use_case(order_id)
    except OrderNotFound as exc:
        raise HTTPException(
            status_code=404,
            detail={"code": "ORDER_NOT_FOUND", "message": str(exc)},
        )
    return order
```

---

## Error Handling and Resilience Patterns

Wrap external calls in adapters that:

- Translate network/HTTP errors into domain-level exceptions.
- Implement retry, circuit breaker, timeout, and fallback strategies where justified.

Deliberately distinguish:

- *Domain errors* (`InsufficientBalance`, `OrderAlreadyShipped`).
- *Infrastructure errors* (`DatabaseUnavailable`, `PaymentGatewayTimeout`).

Example adapter with retry:

```python
import logging
from time import sleep

logger = logging.getLogger(__name__)


class PaymentGatewayTimeout(Exception):
    ...


class ResilientHttpPaymentGateway(HttpPaymentGateway):
    def charge(self, req: ChargeRequest) -> ChargeResult:
        for attempt in range(3):
            try:
                return super().charge(req)
            except TimeoutError as err:
                logger.warning("payment timeout, attempt=%s", attempt + 1)
                if attempt == 2:
                    raise PaymentGatewayTimeout() from err
                sleep(0.2 * (attempt + 1))
```

This stays entirely inside an adapter so your domain and use cases stay ignorant of retries.

---

## Idempotent APIs and Safe Retries

Idempotent APIs let customers retry safely without double-charging, double-creating, or corrupting state.

**Key ideas:**

- An operation is *idempotent* if performing it N times has the same final effect as performing it once.
- Critical for payment, order creation, and any "exactly-once" operations in distributed systems where network failures are common.

**Approaches:**

1. **Use idempotency keys on non-idempotent operations** (e.g., payments).
   - Customer sends an `Idempotency-Key` header.
   - Server stores the key + parameters + result in a durable store.
   - Repeated requests with the same key and parameters return the original result without re-executing the side-effects.

2. **Design resource semantics to be idempotent** by default.
   - For "create if not exists": use natural keys (e.g., email) or unique constraints so subsequent attempts are no-ops.

Python sketch for idempotency keys:

```python
# in an adapter or middleware layer
def process_with_idempotency(key: str, params: dict, handler) -> dict:
    existing = idempotency_store.get(key)
    if existing is not None:
        if existing["params"] != params:
            msg = "Idempotency key reused with different parameters"
            raise ValueError(msg)
        return existing["result"]

    result = handler(params)
    idempotency_store.save(key, {"params": params, "result": result})
    return result
```

---

## API Rate Limiting and Throttling

Rate limiting protects your service from abuse and overload.

**Design considerations:**

- **What to limit:** per API key, per user, per IP, or per token; sometimes per endpoint or per operation class (read vs write).
- **Algorithms:**
  - Token bucket (good for bursts).
  - Leaky bucket (smooths traffic).
  - Fixed / sliding window for simple counters vs precision.
- **Customer experience:**
  - Use `429 Too Many Requests`.
  - Include headers like `X-RateLimit-Limit`, `X-RateLimit-Remaining`, `Retry-After`.

Most guides recommend putting rate limiting at the gateway/load balancer layer (NGINX, API Gateway, Envoy) and tracking counters in a shared cache like Redis for multi-instance setups.

---

## API Evolution and Backward Compatibility

When you change JSON APIs:

- **Additive changes** (new fields) are usually safe.
- For breaking changes: introduce `/v2` endpoints or a new version in the URL or header.

For DB evolution: do "expand and contract" migrations:

1. Add columns/tables while old code still runs.
2. Deploy new code that uses both schemas.
3. Remove old fields in a later release once old code is gone.

This lines up with your clean architecture and migrations sections: "inside" interfaces (ports) can remain stable while adapters handle old/new representations for a period of time.

---

## API Contracts, Schema-First, and Governance

- Maintain OpenAPI specs (FastAPI generates them; you can also use schema-first with `prance`/`connexion`).
- Validate request and response payloads against schemas; treat contract violations as bugs.
- Use **contract tests** between services: tests that verify a consumer's expectations against provider's API (e.g., Pact or custom tests).

Governance:

- Versioning policy (URL or header based) and deprecation schedule written down.
- Review API changes (new fields, endpoints) via ADRs and code review.
