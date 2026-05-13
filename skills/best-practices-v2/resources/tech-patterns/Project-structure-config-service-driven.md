# Service-Driven, Config-Based Architecture with Schema Validation

> A general reference for building any production-grade Python/FastAPI application.  
> Based on FastAPI docs, 12-Factor App, Martin Fowler's patterns, and *Architecture Patterns with Python* (cosmicpython).

---

## The Core Idea

Three rules govern the entire architecture:

1. **Every behaviour lives in a named Service class.** Route handlers are thin HTTP translators — no business logic leaks into them.
2. **Every runtime value that varies by environment lives in a central Settings object.** No `os.getenv()` scattered through service code.
3. **Every data boundary is guarded by a Pydantic schema.** HTTP in, HTTP out, DB read, DB write, inter-service transfer — all validated and typed.

When all three rules hold, the application is predictable, testable, and safe to extend.

---

## When to Use This Pattern

Good fit:
- REST APIs with multiple resource types and domain rules
- Applications where behaviour is driven by runtime configuration (multiple backend providers, feature flags, per-tenant settings)
- Services that must run in multiple environments (local, staging, production) without code changes
- Codebases that will grow over time and need service logic testable without a real database or HTTP client

Not worth the overhead for a simple CRUD wrapper with no business rules and a single environment — use a flat structure there instead.

---

## Directory Layout

```
app/
├── main.py                   # App factory: wire routers, middleware, lifespan
├── dependencies.py           # All FastAPI Depends() functions in one place
├── config/
│   └── settings.py           # Single Pydantic BaseSettings class for the whole app
├── core/
│   ├── constants.py          # String constants, allowed-value sets, enums
│   └── exceptions.py         # Domain exception hierarchy — no HTTP status codes here
├── api/                      # Transport layer — HTTP concerns only
│   ├── resource_a.py         # APIRouter: validate input → call service → map exception → return
│   └── resource_b.py
├── schemas/                  # All Pydantic models — single source of truth for data shape
│   ├── resource_a.py         # ResourceACreate / ResourceAUpdate / ResourceARead
│   └── provider_config.py    # Discriminated unions for polymorphic provider configs
├── services/                 # Business logic — orchestrates repos and other services
│   ├── resource_a_service.py
│   └── providers/            # Used when a concept has multiple backend implementations
│       ├── base.py           # Abstract interface (ABC or Protocol)
│       ├── factory.py        # Registry-based factory
│       ├── provider_x.py     # Concrete implementation X
│       └── provider_y.py     # Concrete implementation Y
├── repositories/             # Data access — one class per aggregate root
│   ├── base_repo.py          # Generic CRUD operations
│   └── resource_a_repo.py    # Domain-specific queries for resource A
└── utils/
    └── ids.py                # Pure helpers — no I/O, no side effects
```

### Layer import rules

| Layer | May import | Must not import |
|---|---|---|
| `api/` | `services/`, `schemas/`, `dependencies`, `core/exceptions` | `repositories/`, DB drivers, `config/` directly |
| `services/` | `schemas/`, `repositories/` (abstract), `core/`, `config/` | `api/`, `fastapi`, HTTP libraries |
| `repositories/` | `schemas/`, `core/`, DB driver | `services/`, `api/` |
| `schemas/` | `pydantic`, stdlib | Everything else |
| `core/` | stdlib only | Everything else |

These rules keep the domain layer (services + schemas + core) free of infrastructure dependencies. Services and business logic are testable with plain `pytest` — no database, no HTTP client needed.

---

## Layer 1 — Configuration

### Pattern: `BaseSettings` + `lru_cache` singleton

```python
# config/settings.py
from functools import lru_cache
from typing import Literal, Optional
from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict

class Settings(BaseSettings):
    # Application
    APP_ENV: Literal["local", "staging", "prod"] = "local"
    APP_NAME: str = "my-service"
    LOG_LEVEL: str = "INFO"

    # Primary datastore
    DATABASE_URL: str                            # required — no default forces explicit configuration
    DATABASE_TLS_ENABLED: Optional[bool] = None  # None = auto-detect from the URL scheme

    # External services — optional so the app starts even if a feature is disabled
    EXTERNAL_API_KEY: Optional[str] = None
    EXTERNAL_API_URL: Optional[str] = None

    # Feature toggles
    ENABLE_CACHE: bool = False
    MAX_BATCH_SIZE: int = 100

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",         # ignore unknown env vars — safe in shared deployment environments
        populate_by_name=True,  # allow both field name and alias to work together
    )

@lru_cache
def get_settings() -> Settings:
    return Settings()
```

### Value priority (highest → lowest)

| Priority | Source | When it applies |
|---|---|---|
| 1 | `Settings(field=value)` constructor kwargs | Test overrides |
| 2 | Real environment variables | Docker, Kubernetes, CI/CD |
| 3 | `.env` file | Local developer machines |
| 4 | Default values in the model | Safe fallbacks |

Production deployments never need to touch source code — environment variables always win.

### Rules

- **Never** call `os.getenv()` inside services, repositories, or schemas. All config flows through `Settings`.
- **Never** write `settings = Settings()` at module level — it prevents test overrides. Use `@lru_cache` + `Depends(get_settings)`.
- **Always** commit a `.env.example` with every key and a placeholder value. This is the developer contract for what variables exist.
- **Never** commit `.env` files containing real secrets.
- Use `Field(alias="OLD_NAME")` with `populate_by_name=True` when renaming an env var — allows migration without breaking existing deployments.
- For production secrets use cloud secret managers (AWS Secrets Manager, GCP Secret Manager, Azure Key Vault) or K8s Secrets mounted as files via `secrets_dir`.

### 12-Factor App alignment

| Factor | How this pattern addresses it |
|---|---|
| III — Config | All config in environment variables, never in source code |
| IV — Backing services | Database URLs and service endpoints live in Settings and are swappable without code changes |
| X — Dev/prod parity | Same database engine in all environments; no engine-switching between local and production |

### Overriding settings in tests

```python
# tests/conftest.py
from fastapi.testclient import TestClient
from app.main import app
from app.config.settings import get_settings, Settings

def override_settings():
    return Settings(
        DATABASE_URL="mongodb://localhost:27017/test_db",
        APP_ENV="local",
    )

app.dependency_overrides[get_settings] = override_settings
client = TestClient(app)
```

No production code needs to change for tests to use a different configuration.

---

## Layer 2 — Schemas

### Core principle: define shape before logic

Write schemas first. Every other layer derives from them. Schemas are the single source of truth for validation, serialization, OpenAPI documentation, and IDE type inference — all at once.

### Three schema classes per entity

Every entity that crosses a layer boundary needs three distinct classes. Collapsing them into one silently degrades either validation (write side) or safety (read side):

```python
# schemas/resource_a.py
from pydantic import BaseModel, Field, ConfigDict
from datetime import datetime
from typing import Optional

# 1. CREATE — all required fields, strict constraints
class ResourceACreate(BaseModel):
    name: str = Field(min_length=1, max_length=200)
    description: Optional[str] = None
    type: str
    config: dict = Field(default_factory=dict)

# 2. UPDATE — every field optional; only provided fields are changed (PATCH semantics)
class ResourceAUpdate(BaseModel):
    name: Optional[str] = Field(default=None, min_length=1, max_length=200)
    description: Optional[str] = None
    config: Optional[dict] = None

# 3. READ — declares exactly what is returned; internal fields are never included
class ResourceARead(BaseModel):
    id: str
    name: str
    description: Optional[str]
    type: str
    status: str
    created_at: datetime
    updated_at: datetime

    model_config = ConfigDict(from_attributes=True)
```

### Discriminated unions for polymorphic provider configs

When the application supports multiple implementations of the same concept (database backends, AI models, storage providers, notification channels) switchable via config, discriminated unions make validation provider-specific. The wrong fields for a given provider are rejected at parse time — before any service code runs:

```python
# schemas/provider_config.py
from pydantic import BaseModel, Field
from typing import Literal, Annotated, Union

class ProviderXConfig(BaseModel):
    provider: Literal["provider_x"]
    host: str
    port: int = 443
    api_key: str

class ProviderYConfig(BaseModel):
    provider: Literal["provider_y"]
    endpoint_url: str
    region: str = "us-east-1"
    access_key: Optional[str] = None

class ProviderZConfig(BaseModel):
    provider: Literal["provider_z"]
    connection_string: str
    pool_size: int = 5

ProviderConfig = Annotated[
    Union[ProviderXConfig, ProviderYConfig, ProviderZConfig],
    Field(discriminator="provider")
]
```

Sending `{"provider": "provider_x"}` without `api_key` is rejected immediately with a clear validation error. **Adding a new provider = add one class + update the union type. No service or factory code changes required.**

### Re-validating stored configs (`TypeAdapter`)

When loading a raw dict from a database or cache back into a typed model at runtime:

```python
from pydantic import TypeAdapter

# raw_config is a plain dict loaded from MongoDB, Redis, or any datastore
typed_config = TypeAdapter(ProviderConfig).validate_python(raw_config)
# typed_config is now ProviderXConfig | ProviderYConfig | ProviderZConfig
# missing required fields raise ValidationError immediately
```

### Internal data transfer objects

Use Python `dataclass` (not Pydantic) for data that only moves between internal services and is never serialized or validated externally:

```python
# schemas/internal.py
from dataclasses import dataclass, field
from typing import Optional

@dataclass
class ProcessedItem:
    id: str
    content: str
    metadata: dict = field(default_factory=dict)

@dataclass
class ResolvedPolicy:
    allowed_types: list[str]
    max_size_bytes: int
    processing_strategy: str
```

### Schema rules

- **Always** declare `response_model=ResourceARead` on every route handler — FastAPI filters output through the schema, preventing accidental exposure of internal fields.
- **Never** share one schema for create, update, and read.
- **Never** put business logic inside `@field_validator` or `@model_validator`. Validators check data shape and format; services enforce business rules.
- **Use** `Field(...)` with constraints (`min_length`, `ge`, `le`, `pattern`) on input schemas — push validation as close to the boundary as possible.
- **Use** `TypeAdapter` to re-validate raw dicts from databases or external stores back into typed models at service entry points.

---

## Layer 3 — Services

### Single-responsibility principle

Each service owns exactly one domain concept or pipeline stage. The name should make the responsibility unmistakable:

| Good name | Bad name | Why the bad name fails |
|---|---|---|
| `ResourceProcessingService` | `ResourceService` | Too broad — create, process, validate, delete? |
| `FileParserService` | `FileHelper` | "Helper" signals undefined scope |
| `NotificationDispatchService` | `NotificationUtils` | "Utils" collects unrelated things |
| `ConfigResolverService` | `Manager` | "Manager" tells you nothing |

### Constructor injection

Services receive every dependency through `__init__`. No module-level globals, no `os.getenv()`, no direct DB imports:

```python
# services/resource_processing_service.py
import logging
from ..config.settings import Settings
from ..repositories.resource_repo import ResourceRepository
from ..services.providers.factory import ProviderFactory
from ..core.exceptions import ResourceNotFoundError, ProcessingError

logger = logging.getLogger(__name__)

class ResourceProcessingService:
    def __init__(
        self,
        settings: Settings,
        resource_repo: ResourceRepository,
        provider_factory: ProviderFactory,
    ):
        self._settings = settings
        self._repo = resource_repo
        self._provider_factory = provider_factory

    def process(self, resource_id: str, payload: dict) -> dict:
        resource = self._repo.find_by_id(resource_id)
        if not resource:
            raise ResourceNotFoundError(f"Resource {resource_id} not found")

        try:
            provider = self._provider_factory.get(resource["provider_config"])
            result = provider.execute(payload)
            self._repo.update(resource_id, {"status": "completed", "result": result})
            return result
        except Exception as e:
            self._repo.update(resource_id, {"status": "failed"})
            raise ProcessingError("Processing failed") from e
```

### Factory + registry for provider switching

For any concept with multiple backend implementations, use a registry dict to map config type strings to service classes. Adding a new implementation never modifies existing code (Open/Closed Principle):

```python
# services/providers/factory.py
from .base import BaseProviderService
from .provider_x import ProviderXService
from .provider_y import ProviderYService
from ...core.exceptions import InvalidConfigError

class ProviderFactory:
    _REGISTRY: dict[str, type[BaseProviderService]] = {
        "provider_x": ProviderXService,
        "provider_y": ProviderYService,
    }

    @classmethod
    def get(cls, config: dict) -> BaseProviderService:
        provider_name = config.get("provider")
        if provider_name not in cls._REGISTRY:
            raise InvalidConfigError(f"Unknown provider: {provider_name!r}")
        return cls._REGISTRY[provider_name](config)
```

**Adding a new provider:** create `provider_z.py`, add one entry to `_REGISTRY`. No other files change.

### Abstract interface contract

Every concrete provider must satisfy the same contract. Define it with `ABC` or `Protocol`:

```python
# services/providers/base.py
from abc import ABC, abstractmethod

class BaseProviderService(ABC):
    @abstractmethod
    def execute(self, payload: dict) -> dict:
        """Run the core operation. Returns a result dict."""

    @abstractmethod
    def health_check(self) -> bool:
        """Return True if the provider is reachable."""

    @abstractmethod
    def teardown(self) -> None:
        """Release any held resources (connections, file handles, etc.)."""
```

Or use `Protocol` for structural (duck-typed) conformance — no explicit inheritance required:

```python
# services/providers/base.py (Protocol variant)
from typing import Protocol

class ProviderServiceProtocol(Protocol):
    def execute(self, payload: dict) -> dict: ...
    def health_check(self) -> bool: ...
    def teardown(self) -> None: ...
```

### Strategy pattern for algorithm dispatch

When one service handles multiple implementations of the same operation, dispatch by a config key instead of nested `if/elif` chains:

```python
# services/processing_strategy_service.py
class ProcessingStrategyService:
    def run(self, strategy: str, data: dict) -> dict:
        dispatch = {
            "strategy_a": self._run_a,
            "strategy_b": self._run_b,
            "strategy_c": self._run_c,
        }
        handler = dispatch.get(strategy)
        if not handler:
            raise ValueError(f"Unknown strategy: {strategy!r}")
        return handler(data)

    def _run_a(self, data: dict) -> dict: ...
    def _run_b(self, data: dict) -> dict: ...
    def _run_c(self, data: dict) -> dict: ...
```

### Service rules

- Services are **never** instantiated directly in route handlers — always injected via `dependencies.py`.
- Services have **no knowledge of HTTP** — no `Request`, `Response`, `HTTPException`, or status codes.
- All exceptions raised by services are **domain exceptions** — the route layer maps them to HTTP codes.
- Services are **synchronous by default**. Use `run_in_threadpool` at the route layer to call sync services from async handlers without blocking the event loop.
- Services **never write queries** — they call repository methods by domain-vocabulary names.

---

## Layer 4 — Repositories

### Generic base + domain-specific extension

```python
# repositories/base_repo.py
from datetime import datetime, UTC
from typing import Optional

class BaseRepository:
    def __init__(self, collection):
        self._col = collection  # pymongo Collection, SQLAlchemy Session, etc.

    def insert(self, doc: dict) -> dict:
        now = datetime.now(UTC).isoformat()
        doc.setdefault("created_at", now)
        doc["updated_at"] = now
        self._col.insert_one(doc)
        return doc

    def find_by_id(self, record_id: str) -> Optional[dict]:
        return self._col.find_one({"id": record_id}, {"_id": 0})

    def update(self, record_id: str, updates: dict) -> Optional[dict]:
        updates["updated_at"] = datetime.now(UTC).isoformat()
        return self._col.find_one_and_update(
            {"id": record_id},
            {"$set": updates},
            return_document=True,
            projection={"_id": 0},
        )

    def delete(self, record_id: str) -> bool:
        return self._col.delete_one({"id": record_id}).deleted_count > 0
```

```python
# repositories/resource_repo.py
from .base_repo import BaseRepository

class ResourceRepository(BaseRepository):
    def list_by_owner(self, owner_id: str) -> list[dict]:
        return list(self._col.find({"owner_id": owner_id}, {"_id": 0}))

    def list_by_status(self, status: str) -> list[dict]:
        return list(self._col.find({"status": status}, {"_id": 0}))

    def find_by_name(self, name: str) -> dict | None:
        return self._col.find_one({"name": name}, {"_id": 0})
```

### Abstract repository interface (enables test fakes)

Define the interface between the service and the concrete repository so services can be tested with an in-memory fake:

```python
# repositories/abstract.py
from typing import Protocol, Optional

class ResourceRepositoryProtocol(Protocol):
    def find_by_id(self, resource_id: str) -> Optional[dict]: ...
    def list_by_owner(self, owner_id: str) -> list[dict]: ...
    def insert(self, doc: dict) -> dict: ...
    def update(self, resource_id: str, updates: dict) -> Optional[dict]: ...
    def delete(self, resource_id: str) -> bool: ...
```

```python
# tests/fakes.py
class FakeResourceRepository:
    def __init__(self):
        self._store: dict[str, dict] = {}

    def insert(self, doc: dict) -> dict:
        self._store[doc["id"]] = doc
        return doc

    def find_by_id(self, resource_id: str) -> Optional[dict]:
        return self._store.get(resource_id)

    def update(self, resource_id: str, updates: dict) -> Optional[dict]:
        if resource_id not in self._store:
            return None
        self._store[resource_id].update(updates)
        return self._store[resource_id]

    def delete(self, resource_id: str) -> bool:
        return self._store.pop(resource_id, None) is not None
```

Service-layer tests use `FakeResourceRepository` — zero database setup, millisecond execution.

### Repository rules

- Repository methods use **domain vocabulary**: `list_by_owner`, `find_by_status`. Not: `execute_query`, `filter_where`, `run_find`.
- **One repository per aggregate root.** No cross-collection query methods.
- Set `created_at` / `updated_at` timestamps in the base repository — never in services or routes.
- **Always** strip storage-internal fields (`{"_id": 0}` for MongoDB, exclude ORM metadata for SQLAlchemy) before returning.
- Services depend on the abstract `Protocol`, not the concrete class — the concrete class is wired only in `dependencies.py`.

---

## Layer 5 — Dependency Injection

### All wiring in one file

`dependencies.py` is the composition root. It is the only place that knows which concrete classes are wired together. Swapping an implementation for a different one means changing one line here — nothing else:

```python
# dependencies.py
from functools import lru_cache
from .config.settings import get_settings
from .services.db_connection import DbConnection
from .repositories.resource_repo import ResourceRepository
from .services.resource_processing_service import ResourceProcessingService
from .services.providers.factory import ProviderFactory

_settings = get_settings()

@lru_cache(maxsize=1)
def _db() -> DbConnection:
    return DbConnection(_settings.DATABASE_URL)

@lru_cache(maxsize=1)
def _resource_repo() -> ResourceRepository:
    return ResourceRepository(_db().get_collection("resources"))

@lru_cache(maxsize=1)
def get_processing_service() -> ResourceProcessingService:
    return ResourceProcessingService(
        settings=_settings,
        resource_repo=_resource_repo(),
        provider_factory=ProviderFactory(),
    )
```

`@lru_cache(maxsize=1)` gives application-scoped singletons without a DI container framework.

### Usage in a route handler

```python
# api/resource_a.py
import logging
from typing import Annotated
from fastapi import APIRouter, Depends, HTTPException
from starlette.concurrency import run_in_threadpool
from ..dependencies import get_processing_service
from ..services.resource_processing_service import ResourceProcessingService
from ..schemas.resource_a import ResourceACreate, ResourceARead
from ..core.exceptions import ResourceNotFoundError, ProcessingError, InvalidConfigError

logger = logging.getLogger(__name__)
router = APIRouter(prefix="/resources", tags=["resources"])

@router.post("/{resource_id}/process", response_model=ResourceARead)
async def process_resource(
    resource_id: str,
    payload: ResourceACreate,
    service: Annotated[ResourceProcessingService, Depends(get_processing_service)],
):
    try:
        result = await run_in_threadpool(service.process, resource_id, payload.model_dump())
        return result
    except ResourceNotFoundError as e:
        raise HTTPException(status_code=404, detail=str(e))
    except (InvalidConfigError,) as e:
        raise HTTPException(status_code=400, detail=str(e))
    except ProcessingError as e:
        raise HTTPException(status_code=422, detail=str(e))
    except Exception:
        logger.exception("Unexpected error processing resource %s", resource_id)
        raise HTTPException(status_code=500, detail="Internal server error")
```

### DI rules

- `run_in_threadpool` is required when calling **synchronous** service methods from an `async` route handler — blocking calls without it stall the entire event loop.
- Use `app.dependency_overrides[get_processing_service] = ...` in tests to inject fakes. No production code changes required.
- Use `Annotated[ServiceType, Depends(factory_fn)]` for cleaner, reusable type signatures.

---

## Layer 6 — Error Handling

### Domain exception hierarchy

```python
# core/exceptions.py

class AppError(Exception):
    """Root for all domain exceptions."""

# Resource state errors
class NotFoundError(AppError): pass
class AlreadyExistsError(AppError): pass

# Input / configuration errors
class InvalidRequestError(AppError): pass
class InvalidConfigError(AppError): pass

# Operation failures — the attempt was made but did not succeed
class ProcessingError(AppError): pass
class ValidationFailedError(ProcessingError): pass

# External system errors
class StorageError(AppError): pass
class StorageWriteError(StorageError): pass
class StorageReadError(StorageError): pass
class ExternalServiceError(AppError): pass
class ExternalServiceTimeoutError(ExternalServiceError): pass
```

The hierarchy matters: catching `StorageError` catches both `StorageWriteError` and `StorageReadError`. Catching `AppError` catches everything domain-defined.

### HTTP mapping — route layer only

```python
# Route handlers map domain exceptions to HTTP codes
try:
    result = await run_in_threadpool(service.process, resource_id, payload)
except NotFoundError as e:
    raise HTTPException(status_code=404, detail=str(e))
except (InvalidRequestError, InvalidConfigError) as e:
    raise HTTPException(status_code=400, detail=str(e))
except ProcessingError as e:
    raise HTTPException(status_code=422, detail=str(e))
except (StorageError, ExternalServiceError) as e:
    raise HTTPException(status_code=502, detail=str(e))
except Exception:
    logger.exception("Unexpected error")
    raise HTTPException(status_code=500, detail="Internal server error")
```

### Exception chaining — always preserve the original traceback

```python
# Wrong — original exception context is lost
try:
    client.write(data)
except ClientError as e:
    raise StorageWriteError("Write failed")

# Correct — original exception visible in the full traceback
try:
    client.write(data)
except ClientError as e:
    raise StorageWriteError("Write failed") from e
```

### Persist failure state before re-raising

When an operation fails partway through, mark the entity `failed` in the database *before* re-raising so the record always reflects reality even if the caller crashes:

```python
try:
    result = provider.execute(payload)
except Exception as e:
    self._repo.update(resource_id, {"status": "failed"})   # persist first
    raise ProcessingError("Execution failed") from e        # then re-raise
```

### Error handling rules

- **Never** import `HTTPException` inside services or repositories.
- **Always** raise domain exceptions from services; routes translate them to HTTP codes.
- **Always** use `logger.exception(...)` (not `logger.error(...)`) before a 500 response — `exception` includes the full traceback.
- **Always** chain exceptions with `raise NewError(...) from original`.
- **Always** persist failure state before re-raising.

---

## Layer 7 — Logging

### Setup in `main.py`

```python
import logging

logging.basicConfig(
    level=settings.LOG_LEVEL,
    format="%(asctime)s | %(levelname)s | %(name)s | %(message)s",
    datefmt="%Y-%m-%dT%H:%M:%S",
)
```

### Per-module loggers

```python
# At the top of every module that emits logs
import logging
logger = logging.getLogger(__name__)
# Results in names like "app.services.resource_processing_service"
# Filterable by prefix in production log routing
```

### Log level guide

| Level | When to use |
|---|---|
| `DEBUG` | Intermediate values, loop counts, branch paths — disabled in production |
| `INFO` | Normal operation milestones: "processing started", "record created" |
| `WARNING` | Recoverable anomaly: retried after timeout, fallback config used |
| `ERROR` | Operation failed, handled: entity marked failed, caller notified |
| `logger.exception(...)` | Unexpected exception — includes full traceback, use before every 500 |

### 12-Factor XI — Logs as event streams

Write logs to `stdout`/`stderr` only — never to files from application code. Configure log shipping (CloudWatch, Datadog, ELK, Loki) at the infrastructure level.

---

## Project Audit Checklist

Use this when setting up a new project or reviewing an existing one.

### Configuration
- [ ] Single `Settings(BaseSettings)` class; no `os.getenv()` anywhere else
- [ ] `@lru_cache` on `get_settings()`; no module-level `Settings()` instantiation
- [ ] `.env.example` committed with all keys and placeholder values
- [ ] `.env` in `.gitignore`
- [ ] Same database engine in all environments (local, staging, production)
- [ ] Secrets injected via environment variables or secret manager — never hardcoded

### Schemas
- [ ] Separate `Create`, `Update`, `Read` schemas per entity
- [ ] `response_model=XxxRead` on every route handler
- [ ] Discriminated unions used for any polymorphic provider config
- [ ] `TypeAdapter` used to re-validate dicts loaded from external stores
- [ ] No business logic inside validators — shape checks only
- [ ] Python `dataclass` used for internal-only transfer objects (no Pydantic overhead)

### Services
- [ ] Each service has a single clearly named responsibility
- [ ] All dependencies injected through `__init__`; no globals, no `os.getenv()`
- [ ] Services import nothing from `api/` or HTTP libraries
- [ ] All exceptions are `AppError` subclasses — no `HTTPException` in services
- [ ] Factory + registry pattern for any multi-provider concept
- [ ] Abstract interface (`ABC` or `Protocol`) for every factory-managed component
- [ ] Registry values kept in sync with discriminator values in schemas

### Repositories
- [ ] One repository class per aggregate root
- [ ] Abstract `Protocol` defined between service and concrete repository
- [ ] `FakeXxxRepository` written for service-layer unit tests
- [ ] `created_at` / `updated_at` set in base repository, not in services
- [ ] Storage-internal fields stripped before returning (e.g. MongoDB `_id`)
- [ ] No query construction outside repository methods

### Dependency Injection
- [ ] All wiring in `dependencies.py` only
- [ ] `@lru_cache(maxsize=1)` on all singleton factory functions
- [ ] Sync service calls wrapped with `run_in_threadpool` in async route handlers
- [ ] `app.dependency_overrides` used for test substitution — no monkeypatching

### Error Handling
- [ ] Domain exception hierarchy in `core/exceptions.py`
- [ ] HTTP status codes appear only in route handlers
- [ ] `logger.exception(...)` called before every 500 response
- [ ] `raise NewError(...) from original` used everywhere
- [ ] Failed entities marked in the database before re-raising

### Logging
- [ ] `logging.basicConfig` configured once in `main.py`
- [ ] `logger = logging.getLogger(__name__)` in every module
- [ ] Logs written to stdout only — no file writes in application code

---

## The 7 Principles

1. **Service = one responsibility.** If you can't name it after a single action or concept, split it.
2. **Schema = the contract.** Define data shapes first. No raw `dict` crosses a layer boundary.
3. **Config = one place.** All env-backed values live in `Settings`. Services receive it via their constructor.
4. **Factory = open for extension.** New providers extend `_REGISTRY` — no existing code is modified.
5. **Route = thin translator.** Route handlers only: parse input → call service → map exception → return response.
6. **Repository = one aggregate.** Each repository owns queries for one resource type. Services never write queries.
7. **Exceptions = domain first.** Services raise domain exceptions. Routes translate them to HTTP status codes.

---

## Anti-Patterns Reference

| Anti-Pattern | Symptom | Fix |
|---|---|---|
| Fat route handler | Handler > 20 lines; imports DB drivers or HTTP clients | Extract all logic to a service |
| `os.getenv()` in services | Config scattered, untestable in isolation | Route all config through `Settings` |
| Raw `dict` returned across layers | No IDE autocomplete; no type safety | Define a typed schema or dataclass |
| `settings = Settings()` at module level | Tests cannot override config | Use `@lru_cache` + `Depends(get_settings)` |
| One schema for all operations | PATCH enforces non-optional fields; GET exposes write fields | Use separate `Create` / `Update` / `Read` schemas |
| Business logic in validators | Validator queries database or calls a service | Move business rules to the service layer |
| No abstract repository interface | Service tightly coupled to concrete DB driver; unit tests need a real DB | Define a `Protocol` between service and repo; write a `FakeRepo` |
| Registry and schema out of sync | A valid schema value causes a runtime `InvalidConfigError` | Keep discriminator values and `_REGISTRY` keys identical |
| Exception wrapping without chaining | Original traceback disappears; root cause is hidden | `raise NewError(...) from original_exc` |
| Blocking I/O in async route handler | Event loop stalls; all concurrent requests queue up | Wrap sync service calls with `run_in_threadpool` |
| Duplicate route registrations | First handler silently wins; second is dead code | Audit all `@router.*` decorators for duplicate paths |
| Queries written in service layer | DB query language leaks into business logic | Move all query construction into repository methods |
| ORM object returned directly from route | Internal DB fields exposed; lazy-load errors in serialization | Always pass through a `Read` response schema |

---

## Sources

- [FastAPI — Bigger Applications](https://fastapi.tiangolo.com/tutorial/bigger-applications/)
- [FastAPI — Settings and Environment Variables](https://fastapi.tiangolo.com/advanced/settings/)
- [FastAPI — Dependency Injection](https://fastapi.tiangolo.com/tutorial/dependencies/)
- [Pydantic Settings Docs](https://docs.pydantic.dev/latest/concepts/pydantic_settings/)
- [The 12-Factor App](https://12factor.net/)
- [Martin Fowler — Repository Pattern](https://martinfowler.com/eaaCatalog/repository.html)
- [Martin Fowler — Anemic Domain Model](https://martinfowler.com/bliki/AnemicDomainModel.html)
- [Architecture Patterns with Python — Introduction](https://www.cosmicpython.com/book/introduction.html)
- [Architecture Patterns with Python — Repository Pattern](https://www.cosmicpython.com/book/chapter_02_repository.html)

---

*Last updated: 2026-04-28*
