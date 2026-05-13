# Configuration, Logging, and Security

---

## Configuration and Environment Management

Production-ready Python apps treat configuration as data and isolate it from code.

**Key practices:**

- Use environment variables, `.env` files (12-factor style), and a config layer (e.g., Pydantic Settings) instead of hard-coding credentials or URLs.
- Have separate configs for `local`, `staging`, `prod` but keep a single codebase; only the environment-specific config differs.

Example Pydantic-based config:

```python
# src/app/config.py
from pydantic import BaseSettings, AnyUrl


class Settings(BaseSettings):
    env: str = "local"
    database_url: AnyUrl
    payment_base_url: AnyUrl
    log_level: str = "INFO"

    class Config:
        env_file = ".env"
        env_file_encoding = "utf-8"


settings = Settings()
```

Your adapters read from `settings` and your entrypoint decides which env to load.

---

## Remote Configuration

Beyond simple env vars, many production apps use **remote config** for tunables (timeouts, thresholds) and to support live changes without redeploys.

- Store config in a central system (e.g., Consul, AWS AppConfig), pull or watch at startup or periodically.
- Keep configuration schema validated (using Pydantic models, etc.).
- Document which values are safe to change at runtime and which require a restart.

```python
from pydantic import BaseModel


class RuntimeConfig(BaseModel):
    payment_timeout_seconds: float = 5.0
    max_retry_attempts: int = 3


# load from remote store or file periodically
runtime_config = RuntimeConfig(**load_from_remote())
```

Your adapters (like `ResilientHttpPaymentGateway`) read from `runtime_config`, so operations can tune behavior without code changes.

---

## Logging

**Core rules:**

- In each module: `logger = logging.getLogger(__name__)`.
- Configure loggers (handlers, formatters, levels) once at the entrypoint or via `logging.config.dictConfig`, not inside libraries.
- Use appropriate levels: `.debug()` for diagnostics, `.info()` for normal ops, `.warning()` for non-fatal anomalies, `.error()` / `.critical()` for failures.

Minimal production logging setup:

```python
# src/app/logging_config.py
import logging
import logging.config


def configure_logging(level: str = "INFO") -> None:
    logging.config.dictConfig(
        {
            "version": 1,
            "disable_existing_loggers": False,
            "formatters": {
                "default": {
                    "format": "%(asctime)s %(levelname)s %(name)s %(message)s",
                },
            },
            "handlers": {
                "console": {
                    "class": "logging.StreamHandler",
                    "formatter": "default",
                },
            },
            "root": {
                "handlers": ["console"],
                "level": level,
            },
        }
    )
```

```python
# src/app/main.py
import logging
from app.logging_config import configure_logging

configure_logging()
logger = logging.getLogger(__name__)

def run() -> None:
    logger.info("Starting app")
    ...

if __name__ == "__main__":
    run()
```

For larger systems, add structured logging (JSON format) and feed logs into centralized systems; modern guides emphasize logs + metrics + traces as the observability triad.

---

## Observability: Metrics, Logs, and Traces Together

- **Metrics** (e.g., Prometheus): request rate, latency, error rate, CPU, memory.
- **Logs**: structured, contextual logs for key events and errors.
- **Traces** (OpenTelemetry/Jaeger/Tempo): show how a request flows across services and where it spends time.

Key practices:

- Expose a `/metrics` endpoint and instrument core operations (e.g., `orders_created_total`, `order_checkout_latency_seconds`).
- Use **structured logs** (JSON) and include correlation IDs or trace IDs in logs to tie them to traces.
- Instrument critical paths with tracing, using OpenTelemetry or similar.

Example: add trace context to logs:

```python
import logging

logger = logging.getLogger(__name__)

def handle_request(request_id: str) -> None:
    logger.info("handling request", extra={"request_id": request_id})
    ...
```

OpenTelemetry-compatible libraries can automatically inject `trace_id` and `span_id` into log records so you can jump from a trace to its logs.

---

## Secrets Management

**Key practices:**

- Never commit secrets (API keys, DB passwords, JWT signing keys).
- Use secret managers (AWS Secrets Manager, HashiCorp Vault, GCP Secret Manager) or K8s Secrets.
- Rotate secrets regularly and document rotation procedures.
- Add secret-scanning to CI (e.g., Gitleaks, TruffleHog).

Example pattern using environment variables (local) but pluggable for secret manager:

```python
# app/secrets.py
import os

def get_db_url() -> str:
    url = os.getenv("DATABASE_URL")
    if not url:
        msg = "DATABASE_URL not set"
        raise RuntimeError(msg)
    return url
```

Later you can swap this out for a provider that talks to AWS SM or Vault while keeping the rest of your code unchanged.

---

## Security Basics

**Input validation and sanitization:**

- Validate all external data (HTTP payloads, forms, files) to prevent injection/XSS.
- Keep Python and all dependencies up-to-date; run tools like `pip-audit`, Safety, or SCA scanners in CI.
- Ensure debug mode is disabled in production (e.g., `DEBUG = False` in Django/FastAPI configs).

Example: validating request payload with Pydantic (FastAPI):

```python
from fastapi import FastAPI
from pydantic import BaseModel, condecimal


class OrderIn(BaseModel):
    user_id: int
    amount: condecimal(gt=0)  # amount > 0


app = FastAPI()


@app.post("/orders")
def create_order(order: OrderIn):
    # call your use case handler safely
    ...
```

This enforces basic constraints at the edge before hitting your domain.

---

## Authentication and Authorization

**Authentication:**

- Prefer standards: OAuth2/OIDC, JWTs, or SSO with your IdP (Keycloak, Auth0, Cognito).
- Never roll your own password hashing; use `passlib`, `argon2-cffi`, or framework-provided methods.

**Authorization:**

- Express permissions at domain level: e.g., `can_view_order(user, order)` inside domain policy modules, not spread across controllers.
- Consider role-based (RBAC) for coarse permissions and attribute-based (ABAC) for complex policies (e.g., region, department).

**Multi-tenancy (if relevant):**

- Decide early:
  - "Shared DB, shared schema, tenant_id column everywhere", or
  - "Shared DB, separate schema per tenant", or
  - "Separate DB per tenant" for high isolation.
- Enforce tenant boundaries at the repository/query layer, not only at UI level.

---

## Privacy and PII Handling

- Tag PII fields explicitly (email, phone, addresses, IDs).
- Centralize anonymization/pseudonymization helpers.
- Define retention policies: how long logs, events, and domain data live; implement deletion/archive jobs.

Compliance-oriented patterns:

- Use separate storage or encryption for sensitive fields.
- Log scrubbing: avoid logging PII or secrets; mask values before logging.
