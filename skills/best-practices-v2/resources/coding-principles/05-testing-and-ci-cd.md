# Testing and CI/CD

Clean and hexagonal architectures improve testability by isolating business logic from infrastructure, so unit tests can run without heavy dependencies.

---

## Testing Pyramid (Python)

- **Unit tests** (`pytest`): Test domain entities and use cases in isolation (mock ports/adapters).
- **Integration tests**: Test adapters against real DBs/HTTP services or local test containers.
- **End-to-end tests**: Hit real HTTP endpoints, maybe via `httpx` or `requests`.

---

## Unit Test Example

```python
# tests/unit/test_create_order.py
from app.use_cases.create_order import CreateOrderCommand, CreateOrderHandler
from app.domain.models import Order


class InMemoryOrderRepo:
    def __init__(self):
        self.saved: list[Order] = []

    def save(self, order: Order) -> None:
        self.saved.append(order)

    def get(self, order_id: int) -> Order | None:
        return next((o for o in self.saved if o.id == order_id), None)


def test_create_order_saves_order():
    repo = InMemoryOrderRepo()
    handler = CreateOrderHandler(order_repo=repo)

    cmd = CreateOrderCommand(user_id=1, amount=10)
    order = handler.handle(cmd)

    assert order in repo.saved
```

---

## pytest with Fixtures (recommended pattern)

- Prefer `pytest` for concise tests, fixtures, parametrize, and rich plugins.
- Mirror app structure in `tests/` (e.g., `tests/use_cases/test_create_order.py`) to keep tests discoverable.
- Use `pytest-cov` and a target coverage percentage, but prioritize meaningful coverage over 100%.

```python
# tests/unit/test_create_order.py
import pytest
from app.use_cases.create_order import CreateOrderCommand, CreateOrderHandler
from app.domain.models import Order


class InMemoryOrderRepo:
    def __init__(self) -> None:
        self.saved: list[Order] = []

    def save(self, order: Order) -> None:
        self.saved.append(order)

    def get(self, order_id: int) -> Order | None:
        return next((o for o in self.saved if o.id == order_id), None)


@pytest.fixture()
def repo() -> InMemoryOrderRepo:
    return InMemoryOrderRepo()


@pytest.fixture()
def handler(repo: InMemoryOrderRepo) -> CreateOrderHandler:
    return CreateOrderHandler(order_repo=repo)


def test_create_order_saves_order(handler: CreateOrderHandler, repo: InMemoryOrderRepo) -> None:
    cmd = CreateOrderCommand(user_id=1, amount=10)
    order = handler.handle(cmd)

    assert order in repo.saved
```

In CI, run `pytest --cov=app --cov-report=xml` and track coverage trends over time.

---

## CI/CD Pipeline

Every commit to `main` or a PR branch should run lint, type-check, and tests.

**Principles:**
- Build artifacts once (e.g., Docker image) and promote them across environments to keep builds reproducible.
- Use infra-as-code (Terraform, Helm charts, etc.) checked into the repo, applied via CI pipeline.

**Example GitHub Actions workflow:**

```yaml
# .github/workflows/ci.yml
name: CI

on:
  push:
    branches: [main]
  pull_request:

jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-python@v5
        with:
          python-version: "3.12"
      - run: pip install -r requirements.txt -r requirements-dev.txt
      - run: black --check src tests
      - run: ruff check src tests
      - run: mypy src
      - run: pytest --cov=app --cov-report=xml
```

Deployment pipeline: build Docker → push to registry → deploy to staging/prod via Kubernetes or another platform.

---

## Containerization

Modern "production-ready Python" advice emphasizes containerization with Docker, multi-stage builds, and using proper app servers (Gunicorn/Uvicorn) instead of dev servers.

**Minimal multi-stage Dockerfile for a FastAPI/ASGI app:**

```dockerfile
# Stage 1 – build wheels
FROM python:3.12-slim AS builder
WORKDIR /app
COPY requirements.txt .
RUN pip wheel --no-deps --wheel-dir /wheels -r requirements.txt

# Stage 2 – runtime
FROM python:3.12-slim
WORKDIR /app
COPY --from=builder /wheels /wheels
RUN pip install --no-cache-dir /wheels/* && rm -r /wheels
COPY . .
ENV PYTHONUNBUFFERED=1
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
```

This pattern reduces image size and ensures a consistent runtime environment across dev/CI/prod.

---

## Contract Tests Between Services

As systems grow, governing APIs and schemas becomes important:

- Use **contract tests** between services: tests that verify a consumer's expectations against provider's API (e.g., Pact or custom tests).
- Validate request and response payloads against schemas; treat contract violations as bugs.

---

## Python Versioning Policy

- Target one or two actively supported CPython versions (e.g., 3.11 and 3.12), based on upstream library support.
- Document EOL dates and plan upgrades before security support ends.
- For public functions/classes, use deprecation warnings:

```python
import warnings

def old_function(...):
    warnings.warn("old_function is deprecated; use new_function", DeprecationWarning)
    ...
```

- Maintain a CHANGELOG with deprecation notices and removal versions.
