# Project and Repository Structure

Modern guidance (Hitchhiker's Guide, Real Python, Dagster) converges on a few core principles: clean top-level, importable code under `src/`, dedicated `tests/` directory, and single source of truth for tooling config.

---

## Core Principles

- **Clean top-level**: root holds only project-defining files (`pyproject.toml`, `README.md`, `LICENSE`, CI configs, Makefile, docs), not application code.
- **Importable code under `src/`**: avoids "import from current working dir" pitfalls and mirrors installed behavior.
- **Dedicated `tests/` directory** that loosely mirrors the package layout.
- **Separation of concerns inside `src/`**: interface layer (API/CLI), domain logic, persistence/integration code split into distinct packages.
- **Single source of truth for tooling config** in `pyproject.toml` and a consistent task runner (Makefile, `taskipy`, `nox`).

---

## Recommended Layout for a Single Python Service

```text
my-service/
  README.md
  LICENSE
  pyproject.toml
  .gitignore
  .editorconfig
  .pre-commit-config.yaml
  Makefile
  .env.example

  docs/
    architecture.md
    api-design.md
    operations.md
    adr/
      0001-hexagonal-architecture.md

  src/
    my_service/
      __init__.py
      config.py           # Pydantic/env config
      logging_config.py   # logging setup
      errors.py           # shared exception hierarchy

      domain/             # entities, value objects, domain services
        __init__.py
        models.py
        events.py

      use_cases/          # application services
        __init__.py
        create_order.py
        process_payment.py

      ports/              # interfaces for persistence, gateways, queues
        __init__.py
        order_repo.py
        payment_gateway.py

      adapters/           # infra implementations of ports
        __init__.py
        db_order_repo.py
        http_payment_gateway.py
        message_bus.py

      interfaces/         # driving adapters
        __init__.py
        api/
          __init__.py
          routes_orders.py
        cli/
          __init__.py
          main.py         # Typer/Click entrypoint
        workers/
          __init__.py
          tasks.py        # Celery/RQ tasks calling use cases

  tests/
    unit/
      domain/
      use_cases/
    integration/
      adapters/
      api/
    e2e/

  scripts/
    migrate_db.py
    seed_data.py
```

---

## Standard Modules Inside `src/`

A few modules are especially useful to standardize so every repo looks familiar:

- `config.py` — Pydantic `BaseSettings` class + `Settings` singleton reading `.env` / env vars.
- `logging_config.py` — `configure_logging()` that sets up structured logging; called once in entrypoints.
- `errors.py` — Base exception types: `DomainError`, `InfraError`, `ValidationError`, etc.
- `metrics.py` (optional) — Helpers to emit metrics (Prometheus/OpenTelemetry) from use cases/adapters.
- `schemas/` (optional) — Pydantic DTOs for HTTP and message payloads, separate from domain entities.

---

## Root-level Files and What They Do

- `README.md` — how to install, run, test, and contribute.
- `LICENSE` — OSS license or "All rights reserved".
- `pyproject.toml` — dependencies and configuration for tools like black, ruff, mypy, pytest.
- `.gitignore` — ignore virtualenvs, caches, build artifacts.
- `.editorconfig` — enforces indentation, line endings, final newline across editors.
- `.env.example` — documents required environment variables without leaking secrets (actual `.env` is git-ignored).
- `.pre-commit-config.yaml` — runs `black`, `ruff`/`flake8`, `mypy`, etc. on commit so `git commit` runs the same checks as CI.
- `CONTRIBUTING.md` — setup instructions, coding standards, PR process.
- `CODEOWNERS` — path-based ownership for reviews (if using GitHub/GitLab).
- `.github/workflows/ci.yml` — wraps `make check` plus any build/deploy steps.

---

## Makefile: Opinionated Task Catalog

Makefiles shine as a thin UX layer over long commands. Principles:

- `.DEFAULT_GOAL := help` so `make` prints available commands.
- `.PHONY` for all logical targets (`test`, `lint`, `format`, etc.).
- Name targets by *intent*, not tool: `test`, `lint`, `format`, `check`, `run`, `dev-up`, `dev-down`.
- Use variables (`PYTHON`, `ENV`) to allow overrides.

```makefile
# Makefile
.DEFAULT_GOAL := help

PYTHON ?= python3
ENV ?= local

.PHONY: help install test lint format check run dev-up dev-down migrate pre-commit clean

help: ## Show this help
	@grep -E '^[a-zA-Z_-]+:.*##' $(MAKEFILE_LIST) | \
		sort | \
		awk 'BEGIN {FS = ":.*##"}; {printf "\033[36m%-18s\033[0m %s\n", $$1, $$2}'

install: ## Install dev dependencies
	$(PYTHON) -m pip install -r requirements.txt -r requirements-dev.txt

test: ## Run tests
	$(PYTHON) -m pytest tests

lint: ## Run static analysis (ruff + mypy)
	ruff check src tests
	mypy src

format: ## Format code (black + isort)
	black src tests
	isort src tests

check: lint test ## Run lint and tests

run: ## Run the API locally
	ENV=$(ENV) $(PYTHON) -m my_service.interfaces.api.main

dev-up: ## Start local dependencies (DB, cache, etc.)
	docker compose up -d

dev-down: ## Stop local dependencies
	docker compose down

migrate: ## Run database migrations
	ENV=$(ENV) alembic upgrade head

pre-commit: ## Run all pre-commit hooks
	pre-commit run --all-files

clean: ## Remove build and cache artifacts
	find . -name "__pycache__" -type d -exec rm -rf {} +
	rm -rf .pytest_cache .mypy_cache build dist
```

---

## Example `pyproject.toml` Snippet

```toml
[tool.black]
line-length = 88

[tool.ruff]
line-length = 88
select = ["E", "F", "W", "I"]

[tool.mypy]
python_version = "3.11"
strict = true
```

---

## Local Dev and Reproducible Environments

- Use `pyproject.toml` with a tool like `poetry` or `uv` for dependency management; lock dev and prod deps.
- Standardize on a dev container or `docker-compose` that spins up DB, cache, message broker.
- Provide `make` targets or `invoke`/`tox` commands: `make test`, `make lint`, `make format`, `make run-api`, `make run-worker`.

This reduces "works on my machine" drift and makes CI fully reproducible.

---

## Monorepo Variant

If you have multiple services/libraries in one repo:

```text
my-org-monorepo/
  pyproject.toml        # shared tool config
  .pre-commit-config.yaml
  Makefile              # dispatches to libs/projects
  libs/
    common-lib/
      pyproject.toml
      src/common_lib/...
      tests/...
  services/
    orders-service/
      pyproject.toml
      src/orders_service/...
      tests/...
    payments-service/
      ...
```

Patterns:

- Keep **shared tooling configs at root** (pre-commit, global Makefile, maybe top-level `pyproject.toml` with tool sections).
- Use `libs/` for reusable packages and `services/` (or `apps/`) for deployable apps.
- Use a task runner (Makefile or `uv` workspaces, Earthly, Dagger) to run `lint`/`test` only on changed projects.

---

## Internal Libraries and Reuse Strategy

Once you have multiple services, avoid copy-pasting cross-cutting logic.

**Patterns:**

- Create internal packages for: cross-service domain modules (careful with coupling), observability/logging setup, error types, HTTP client wrappers, and utilities.
- Publish them as versioned wheels to a private index (Artifactory, Nexus, GitHub Packages) and consume like any other dependency.

Rules:

- Keep internal libs **framework-agnostic** (no FastAPI or Django imports); they should feel like reusable "core" components.
- Each service still owns its clear boundaries; don't create a giant "common" dumping ground.

---

## Templates and Automation for Bootstrapping

Instead of hand-creating all of this each time, cookiecutter-style templates enforce repo standards.

- Cookiecutter copies a directory tree and fills in names (project, package, author, etc.), letting you encode your standard layout + Makefile + configs once.
- Some modern community templates bundle `uv`, `ruff`, `pytest`, `coverage`, `nox`, `pre-commit`, and GitHub Actions out of the box.
- Adopt one of these or fork and adapt it to your house style, then use it as your "official" generator for new repos.
