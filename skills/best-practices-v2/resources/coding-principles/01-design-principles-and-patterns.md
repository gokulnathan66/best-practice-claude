# Design Principles and Patterns

For a scalable, maintainable, production-ready Python project, combine solid design principles (SOLID, DRY, KISS, YAGNI), clean architecture boundaries, and consistent engineering practices (testing, tooling, Git discipline). SOLID and clean architecture give you the "shape" of the system; PEP 8, tests, and tooling keep the day-to-day codebase healthy.

---

## Core Design Principles

### SOLID (in Python terms)

SOLID is a set of five object-oriented design principles aimed at making code more understandable, flexible, and maintainable.

- **S – Single Responsibility Principle (SRP)**
  A module/class should have one reason to change.
- **O – Open/Closed Principle (OCP)**
  Open for extension, closed for modification.
- **L – Liskov Substitution Principle (LSP)**
  Subtypes should be substitutable for their base types without breaking correctness.
- **I – Interface Segregation Principle (ISP)**
  Many small interfaces are better than one large "fat" interface.
- **D – Dependency Inversion Principle (DIP)**
  Depend on abstractions, not concretions.

**Python SRP / DIP example (payment processing)**

Bad (violates SRP and DIP: talks to HTTP API, logs, and has business rules in one place):

```python
import requests

class PaymentService:
    def pay(self, user_id: int, amount: float) -> bool:
        print(f"Charging {user_id} {amount}")
        resp = requests.post(
            "https://payments.example.com/charge",
            json={"user_id": user_id, "amount": amount},
            timeout=5,
        )
        if resp.status_code != 200:
            return False
        data = resp.json()
        if data["status"] == "ok" and amount < 1000:
            # Business rule hidden here
            return True
        return False
```

Good (SRP: business rules isolated; DIP: depend on a "port" interface instead of `requests` directly):

```python
from abc import ABC, abstractmethod
from dataclasses import dataclass


@dataclass
class ChargeRequest:
    user_id: int
    amount: float


@dataclass
class ChargeResult:
    success: bool
    raw_response: dict | None = None


class PaymentGateway(ABC):
    @abstractmethod
    def charge(self, req: ChargeRequest) -> ChargeResult:
        ...


class HttpPaymentGateway(PaymentGateway):
    def __init__(self, base_url: str, client):
        self.base_url = base_url
        self.client = client  # e.g. requests.Session

    def charge(self, req: ChargeRequest) -> ChargeResult:
        resp = self.client.post(
            f"{self.base_url}/charge",
            json={"user_id": req.user_id, "amount": req.amount},
            timeout=5,
        )
        ok = resp.status_code == 200 and resp.json().get("status") == "ok"
        return ChargeResult(success=ok, raw_response=resp.json())


class PaymentService:
    def __init__(self, gateway: PaymentGateway):
        self.gateway = gateway

    def pay(self, user_id: int, amount: float) -> bool:
        if amount <= 0:
            return False
        result = self.gateway.charge(ChargeRequest(user_id, amount))
        return result.success and amount < 1000
```

Here `PaymentService` is pure business logic; adapters can be swapped or mocked.

---

### DRY, KISS, YAGNI

- **DRY (Don't Repeat Yourself)**
  Avoid duplicating knowledge across the codebase; factor shared behavior into functions, classes, or modules.
- **KISS (Keep It Simple, Stupid)**
  Prefer the simplest design that meets requirements; avoid premature abstraction and over-engineering.
- **YAGNI (You Aren't Gonna Need It)**
  Don't build features, abstractions, or extension points until you have a real requirement.

In practice: extract common logic only when you've seen it at least twice, maybe three times, and the abstraction is obvious; otherwise keep code straightforward.

---

## Essential Design Patterns

Patterns give you reusable templates for recurring design problems.

### High-level pattern overview

| Category   | Pattern   | When to use                               | Python-specific example         |
|------------|-----------|-------------------------------------------|---------------------------------|
| Creational | Factory   | Choosing implementation at runtime        | Selecting storage backend       |
| Creational | Builder   | Building complex objects step by step     | Building config / HTTP request  |
| Structural | Adapter   | Wrap incompatible API into your interface | Wrap third-party SDK            |
| Structural | Facade    | Simplify complex subsystem                | Single class over many services |
| Structural | Decorator | Add cross-cutting concerns dynamically    | Logging, caching                |
| Behavioral | Strategy  | Swap algorithms at runtime                | Different pricing rules         |
| Behavioral | Observer  | React to events/changes                   | Domain events / callbacks       |
| Behavioral | Command   | Encapsulate actions as objects            | Task queue / undo               |

---

### Factory (creational)

```python
from abc import ABC, abstractmethod


class Storage(ABC):
    @abstractmethod
    def save(self, key: str, data: bytes) -> None:
        ...


class LocalStorage(Storage):
    def save(self, key: str, data: bytes) -> None:
        with open(key, "wb") as f:
            f.write(data)


class S3Storage(Storage):
    def __init__(self, bucket, client):
        self.bucket = bucket
        self.client = client

    def save(self, key: str, data: bytes) -> None:
        self.client.put_object(Bucket=self.bucket, Key=key, Body=data)


def storage_factory(kind: str, **kwargs) -> Storage:
    if kind == "local":
        return LocalStorage()
    if kind == "s3":
        return S3Storage(kwargs["bucket"], kwargs["client"])
    msg = f"Unknown storage kind: {kind}"
    raise ValueError(msg)
```

This lets you switch storage without changing call-sites (helps OCP and DIP).

---

### Strategy (behavioral)

```python
from abc import ABC, abstractmethod


class PricingStrategy(ABC):
    @abstractmethod
    def calculate(self, base_price: float) -> float:
        ...


class RegularPricing(PricingStrategy):
    def calculate(self, base_price: float) -> float:
        return base_price


class BlackFridayPricing(PricingStrategy):
    def calculate(self, base_price: float) -> float:
        return base_price * 0.7


class CheckoutService:
    def __init__(self, strategy: PricingStrategy):
        self.strategy = strategy

    def total(self, base_price: float) -> float:
        return self.strategy.calculate(base_price)
```

Switching pricing behavior is just swapping `PricingStrategy` instances.

---

### Adapter (structural)

```python
class EmailSender:
    def send_email(self, to: str, subject: str, body: str) -> None:
        raise NotImplementedError


class SmtpEmailAdapter(EmailSender):
    def __init__(self, smtp_client):
        self.smtp_client = smtp_client

    def send_email(self, to: str, subject: str, body: str) -> None:
        self.smtp_client.send(to=to, subject=subject, body=body)
```

Your application depends on `EmailSender`, not the concrete SMTP client.

---

### Decorator (structural)

```python
import time
from collections.abc import Callable
from functools import wraps
from typing import TypeVar

T = TypeVar("T")

def logged(fn: Callable[..., T]) -> Callable[..., T]:
    @wraps(fn)
    def wrapper(*args, **kwargs) -> T:
        start = time.perf_counter()
        result = fn(*args, **kwargs)
        duration = time.perf_counter() - start
        print(f"{fn.__name__} took {duration:.3f}s")
        return result
    return wrapper


@logged
def process_order(order_id: int) -> None:
    ...
```

Decorators are Python's natural way to implement cross-cutting concerns.
