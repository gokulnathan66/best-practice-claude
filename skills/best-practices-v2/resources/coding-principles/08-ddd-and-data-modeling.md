# Domain-Driven Design and Data Modeling

Several Python examples show combining DDD (entities, value objects, aggregates) with hexagonal architecture to keep complex domains manageable.

---

## DDD Core Concepts

- **Entities**: long-lived objects identified by ID; mutable domain objects.
- **Value Objects**: immutable, equality by value, encapsulate concepts like `Money`, `Address`.
- **Aggregates**: cluster of entities + value objects with a single aggregate root, defining consistency boundaries.
- **Domain services**: operations that don't naturally belong to a single entity (e.g., complex pricing rules).

In your structure: `domain/` hosts these building blocks, `use_cases/` orchestrate them, `ports/` expose repositories, and `adapters/` implement persistence.

---

## DDD Value Object and Aggregate Example

```python
from __future__ import annotations
from dataclasses import dataclass
from decimal import Decimal
from uuid import UUID, uuid4


@dataclass(frozen=True)
class Money:
    amount: Decimal
    currency: str = "INR"

    def __post_init__(self) -> None:
        if self.amount < 0:
            raise ValueError("Amount must be non-negative")

    def __add__(self, other: "Money") -> "Money":
        if self.currency != other.currency:
            msg = "Cannot add different currencies"
            raise ValueError(msg)
        return Money(self.amount + other.amount, self.currency)


@dataclass
class OrderLine:
    product_id: str
    quantity: int
    price: Money


@dataclass
class Order:
    id: UUID
    user_id: int
    lines: list[OrderLine]

    @classmethod
    def create(cls, user_id: int) -> "Order":
        return cls(id=uuid4(), user_id=user_id, lines=[])

    def add_line(self, line: OrderLine) -> None:
        self.lines.append(line)

    @property
    def total(self) -> Money:
        total = Money(Decimal("0"), currency="INR")
        for line in self.lines:
            total += Money(line.price.amount * line.quantity, line.price.currency)
        return total
```

---

## Database Schema Management and Migrations

Production apps must handle schema evolution in lock-step with code.

**Key practices:**

- Never mutate schemas manually in prod; use versioned migrations committed to the repo.
- Keep forward-compatible migrations:
  - Add new columns as nullable, deploy code that writes to both, backfill, then make non-nullable and remove old columns in a later migration.

Illustrative Alembic migration:

```python
from alembic import op
import sqlalchemy as sa

revision = "202605051200"
down_revision = "202604011200"

def upgrade() -> None:
    op.add_column("orders", sa.Column("currency", sa.String(length=3), nullable=True))
    op.execute("UPDATE orders SET currency = 'INR' WHERE currency IS NULL")
    op.alter_column("orders", "currency", nullable=False)

def downgrade() -> None:
    op.drop_column("orders", "currency")
```

Tie this to your clean architecture: `adapters` map domain models to schema; migrations evolve the schema.

---

## Data Modeling: Auditability, Soft Deletes, and History

**Auditability:**

- Add `created_at`, `updated_at`, maybe `created_by`, `updated_by` to key tables.
- Consider an audit log or event stream (append-only) for sensitive actions (e.g., financial ops).

**Soft deletes:**

- Instead of deleting rows, add `deleted_at` or `is_deleted` and filter in repositories.
- Combine with archive jobs to move old data to cold storage.

**History:**

- For critical entities (e.g., pricing rules), maintain versioned records (e.g., `price_rules` with `valid_from`, `valid_to`).
- Domain logic always queries using "as of now" or "as of timestamp".

These fit naturally into your `domain` and `adapters` layers, with repositories enforcing filters and representing history.
