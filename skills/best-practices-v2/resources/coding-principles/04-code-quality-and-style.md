# Code Quality and Style

PEP 8 is the official style guide for Python code; it standardizes naming, layout, and other practices to enhance readability and maintainability.

---

## Naming Conventions (PEP 8)

- **Modules, functions, variables**: `snake_case` (`calculate_total`, `order_id`).
- **Classes and exceptions**: `CapWords` / `CamelCase` (`OrderService`, `PaymentError`).
- **Constants**: `UPPER_SNAKE_CASE`.

---

## Layout Rules

- 4 spaces per indent, no tabs.
- Lines ≤ 79 characters for code (approx.), so review tools/side-by-side diffs stay readable.
- Two blank lines around top-level `class`/`def`, one blank line between methods.

Bad:

```python
def calc(a,b,c):
  x=a+b
  if x>10:print("big");return x*c
  return x
```

Good:

```python
def calculate_total_price(subtotal: float, tax_rate: float, multiplier: float) -> float:
    tax = subtotal * tax_rate
    total = subtotal + tax
    if total > 10:
        print("big")
        return total * multiplier
    return total
```

---

## Readability Guidelines

- Keep functions short and focused (ideally one conceptual responsibility).
- Group code by domain concepts, not by technical concerns only: `orders/`, `payments/` etc., rather than only `utils/`, `helpers/`.
- Avoid "god modules/classes" and "misc utils"; extract cohesive modules instead.

---

## Bad vs Good: Magic Booleans vs Expressive Abstractions

Bad:

```python
def send_notification(user, msg, urgent=False, sms=False, email=True):
    ...
```

Good:

```python
from enum import Enum, auto


class Channel(Enum):
    EMAIL = auto()
    SMS = auto()


def send_notification(user, msg: str, channels: list[Channel]) -> None:
    ...
```

---

## Code Quality Tools

PEP 8-aligned tools and static analysis improve consistency and catch issues early.

- **Formatters**: `black` (auto-format), `isort` (import sorting).
- **Linters**: `ruff` or `flake8` (style + simple static checks).
- **Type checking**: `mypy`, `pyright` or `pyre` to leverage type hints.
- **Testing**: `pytest`, `pytest-cov` for coverage.
- **Pre-commit hooks**: run lint/format/type-check on each commit (`pre-commit` framework).

---

## Standard Modules to Use (or Avoid)

Use these standard modules for consistency:

- `logging` for logs (no bare `print` in non-demo code).
- `pathlib` instead of bare `os.path` for filesystem paths.
- `dataclasses` and `typing` (`Protocol`, `TypedDict`, `Literal`) for domain models and ports.
- `pydantic` (or similar) for config and request/response validation.
- `pytest` for tests, with `conftest.py` fixtures.

You can encode these preferences in your README and in lint rules (e.g., banning `print()` outside tests).

---

## Coding Standards Checklist (Enforceable)

- Every non-trivial module must have tests.
- Domain code must not import from adapters or frameworks.
- All new functions/classes must be type-hinted.
- No direct `requests` calls outside adapter modules.

**PR checklist:**

- [ ] Code respects module boundaries (domain ← use_cases ← interfaces/adapters).
- [ ] New endpoints follow API contract guidelines (versioning, error shape, pagination).
- [ ] Logging at INFO/WARN/ERROR is meaningful and not verbose.
- [ ] Tests added/updated; CI green.
