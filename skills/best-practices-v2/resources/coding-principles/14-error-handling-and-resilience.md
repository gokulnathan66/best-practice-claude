# Error Handling and Resilience

Error handling is a design decision, not an afterthought bolted on with a `try/except`
wrapping everything.

---

## Catch Only What You Can Handle

- Don't catch `Exception` broadly just to swallow it — catch the specific exception
  you know how to recover from, and let everything else propagate.
- If you catch something you can't meaningfully act on, re-raise it (or don't catch
  it at all). A bare `except: pass` hides real bugs.

```python
# Bad — hides everything, including bugs
try:
    charge_card(order)
except Exception:
    pass

# Good — handles the one failure mode you can act on
try:
    charge_card(order)
except CardDeclinedError as exc:
    return PaymentResult.declined(reason=exc.reason)
# NetworkError, ValidationError, etc. propagate to the caller
```

---

## Fail Fast

- Validate preconditions at the boundary (API edge, function entry) and raise
  immediately — don't let bad state travel deep into the call stack before it
  surfaces as a confusing error three layers down.
- Prefer raising a domain-specific exception over returning `None`/`-1`/sentinel
  values that the caller might forget to check.

---

## Exception Hierarchy

- Define a small hierarchy of domain exceptions instead of raising bare `Exception`
  or generic `ValueError` everywhere — it lets callers catch precisely.

```python
class DomainError(Exception):
    """Base for all domain-level errors."""


class OrderNotFoundError(DomainError):
    def __init__(self, order_id: str) -> None:
        super().__init__(f"Order {order_id} not found")
        self.order_id = order_id


class InsufficientStockError(DomainError):
    pass
```

---

## Retry Transient Failures — With Backoff

- Retry only errors known to be transient (timeouts, `503`, connection resets) —
  never retry validation errors or `4xx` client errors.
- Use exponential backoff with jitter to avoid a thundering herd against a
  recovering dependency.

```python
import random
import time

def call_with_retry(fn, max_attempts: int = 3, base_delay: float = 0.5):
    for attempt in range(1, max_attempts + 1):
        try:
            return fn()
        except TransientError:
            if attempt == max_attempts:
                raise
            delay = base_delay * (2 ** (attempt - 1)) + random.uniform(0, 0.1)
            time.sleep(delay)
```

---

## Circuit Breakers

- When a downstream dependency is failing repeatedly, stop calling it for a cooldown
  window instead of retrying into a dead service — fail fast for callers and give
  the dependency room to recover.
- Track state per dependency: `CLOSED` (normal) → `OPEN` (failing, short-circuit
  calls) → `HALF_OPEN` (probe with one request) → back to `CLOSED` or `OPEN`.
- Libraries: `pybreaker`, or a hand-rolled counter + timestamp if the dependency
  count is small.

---

## Graceful Degradation

- Define what "degraded but still useful" looks like for each critical path —
  e.g., serve cached recommendations if the personalization service is down,
  rather than failing the whole page.
- Make degradation visible: log/metric when a fallback path is taken so it doesn't
  silently become the permanent behavior.

```python
def get_recommendations(user_id: str) -> list[Product]:
    try:
        return personalization_client.get(user_id)
    except (TimeoutError, ServiceUnavailableError):
        logger.warning("personalization unavailable, using fallback", extra={"user_id": user_id})
        return fallback_repo.get_popular_products()
```

---

## Consistent Error Shape at the Edge

- Every error crossing an API boundary should have the same shape (see
  `07-api-design.md` for the JSON contract) — callers write one error-parsing path,
  not one per endpoint.
- Never leak internals (stack traces, SQL, raw exception messages) in a response
  body — log the detail, return a stable error code and message to the caller.
