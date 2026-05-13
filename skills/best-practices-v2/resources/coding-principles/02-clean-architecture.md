# Clean Architecture

Clean, hexagonal, and traditional layered architectures all aim to separate business rules from infrastructure, differing mainly in how they express boundaries.

---

## Layered Architecture

- Layers: `presentation → application → domain → infrastructure`.
- Simple to start, but often devolves into everything knowing about everything if not enforced.
- Good for MVPs or small services; enforce dependency direction and avoid "reach through" (e.g., UI directly using repositories).

---

## Hexagonal (Ports and Adapters)

Hexagonal architecture separates the core domain and application logic (the "inside") from external systems via ports (interfaces) and adapters (implementations).

- **Primary adapters**: drive the app (HTTP controllers, CLI, message consumers).
- **Secondary adapters**: implement ports to talk to DBs, queues, external APIs.
- **Dependency rule**: core depends only on ports; adapters depend on the core.

Example "port" and adapter in Python (furthering the storage example):

```python
# src/app/ports/order_repo.py
from abc import ABC, abstractmethod
from typing import Protocol
from .models import Order


class OrderRepository(Protocol):  # or ABC
    @abstractmethod
    def save(self, order: Order) -> None:
        ...

    @abstractmethod
    def get(self, order_id: int) -> Order | None:
        ...
```

```python
# src/app/adapters/db_order_repo.py
from app.ports.order_repo import OrderRepository
from app.domain.models import Order


class SqlAlchemyOrderRepository(OrderRepository):
    def __init__(self, session_factory):
        self._session_factory = session_factory

    def save(self, order: Order) -> None:
        with self._session_factory() as session:
            session.add(order)
            session.commit()

    def get(self, order_id: int) -> Order | None:
        with self._session_factory() as session:
            return session.get(Order, order_id)
```

Use cases take ports as constructor args; frameworks wire adapters at startup.

---

## Clean Architecture and Microservices

Clean architecture makes the "dependency rule" explicit: outer circles (frameworks, UIs, DBs) depend on inner circles (use cases, entities), never the reverse.

- For a single service, treat it as a clean-architecture module as shown above.
- When scaling into microservices, keep each service internally clean/hexagonal; microservices are a deployment choice, not an excuse to skip modularity.

Many successful systems start with a simple layered monolith and evolve into more modular or microservice architectures as complexity grows.

---

## Example Layout for a Monolith (clean/hexagonal-style)

```text
project/
  pyproject.toml / setup.cfg
  src/
    app/
      __init__.py
      config.py
      main.py           # entrypoint (CLI / ASGI)
      domain/           # pure domain model
        __init__.py
        entities.py
        value_objects.py
        events.py
      use_cases/        # application services
        __init__.py
        create_order.py
        process_payment.py
      ports/            # interfaces (repositories, gateways)
        __init__.py
        order_repo.py
        payment_gateway.py
      adapters/         # infrastructure impls of ports
        __init__.py
        db_order_repo.py
        http_payment_gateway.py
      interfaces/       # driving adapters (HTTP, CLI, workers)
        __init__.py
        api/
          __init__.py
          routes_orders.py
        cli/
          __init__.py
          commands.py
  tests/
    unit/
    integration/
  scripts/
    migrate_db.py
    seed_data.py
```

Principles: domain has no framework imports; frameworks and I/O depend on the core, never the reverse.

---

## Dependency Injection and Wiring

Python doesn't enforce DI frameworks, but explicit wiring keeps your edges clear and testable.

**Patterns:**

- "Poor man's DI": build object graphs in a `bootstrap` module / function; pass dependencies via constructors.
- Optionally, use a container library (`punq`, `lagom`, `dependency-injector`) to wire adapters and use cases, especially in large apps.

Example bootstrap:

```python
# src/app/bootstrap.py
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from app.config import settings
from app.adapters.db_order_repo import SqlAlchemyOrderRepository
from app.use_cases.create_order import CreateOrderHandler


def build_create_order_handler() -> CreateOrderHandler:
    engine = create_engine(settings.database_url)
    SessionFactory = sessionmaker(bind=engine)
    order_repo = SqlAlchemyOrderRepository(SessionFactory)
    return CreateOrderHandler(order_repo=order_repo)
```

Your FastAPI endpoints then depend on `CreateOrderHandler`, either via `Depends` or manual injection.

---

## Bad vs Good: Mixed Concerns vs Separated Layers

Bad (endpoint talks directly to DB and embeds business rules):

```python
# routes_orders.py
from fastapi import APIRouter
from sqlalchemy.orm import Session

router = APIRouter()

@router.post("/orders")
def create_order(user_id: int, amount: float, db: Session):
    if amount <= 0:
        raise ValueError("amount must be positive")
    # business rule + persistence + HTTP mixing
    order = Order(user_id=user_id, amount=amount)
    db.add(order)
    db.commit()
    return {"id": order.id}
```

Good (delegate to application layer):

```python
# use_cases/create_order.py
from dataclasses import dataclass
from app.ports.order_repo import OrderRepository
from app.domain.models import Order


@dataclass
class CreateOrderCommand:
    user_id: int
    amount: float


class CreateOrderHandler:
    def __init__(self, order_repo: OrderRepository):
        self.order_repo = order_repo

    def handle(self, cmd: CreateOrderCommand) -> Order:
        if cmd.amount <= 0:
            raise ValueError("amount must be positive")
        order = Order.create(cmd.user_id, cmd.amount)
        self.order_repo.save(order)
        return order
```

```python
# interfaces/api/routes_orders.py
from fastapi import APIRouter, Depends
from app.use_cases.create_order import CreateOrderCommand, CreateOrderHandler

router = APIRouter()

@router.post("/orders")
def create_order(
    payload: CreateOrderCommand,
    handler: CreateOrderHandler = Depends(),  # wired via DI container
):
    order = handler.handle(payload)
    return {"id": order.id}
```
