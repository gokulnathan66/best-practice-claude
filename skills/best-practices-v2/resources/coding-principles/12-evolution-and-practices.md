# Evolution, Git Workflow, and Team Practices

---

## Git and Branching Best Practices

### General Git Workflow

- Keep `main` (or `master`) always releasable.
- Use short-lived feature branches (`feature/xyz`) that merge via PRs.
- Prefer small, focused commits with meaningful messages (`feat: add order creation use case`).
- Use code reviews to enforce architecture rules (e.g., no imports from `adapters` into `domain`).

### Branching Strategies

- **Trunk-based** (recommended for most teams):
  - Small branches, frequent merges into `main`.
  - Feature flags for incomplete work.
- **GitFlow-style**:
  - `develop`, `release/*`, `hotfix/*` branches; useful for large organizations with formal release train, but heavier process.

Enforce protection rules: require checks (tests, linters) to pass before merging into `main`.

### Trunk-Based Development Details

- Prefer trunk-based development: small, frequent merges to `main`, feature branches are short-lived and often use feature flags.
- Avoid long-running branches like `develop` unless you truly need GitFlow complexity.
- Keep `main` always green (tests passing) so it's continuously deployable.

Explicit naming policy:

- Feature branches: `feat/<ticket-id>-short-description`.
- Bugfix branches: `fix/<ticket-id>-description`.
- Require at least one review and passing CI before merge.

---

## Scaling the Project Over Time

Clean/hexagonal architectures, by decoupling business logic from external systems, make it easier to evolve, optimize, and extract parts of the system as it grows.

1. **Start with a modular monolith**
   - Use clean/hexagonal structure from day one, even in a single codebase.
   - Define ports for external systems early (DB, cache, message bus, external APIs).

2. **Add horizontal scaling and operational concerns**
   - Stateless application layer (no session or in-memory state) to support multiple instances.
   - Move expensive work to background workers (e.g., Celery, RQ, custom queue consumer).
   - Introduce caching at clear boundaries (e.g., repository level, external API adapters).

3. **Observe and refactor by seams**
   - Use metrics and logs to find hot paths and tightly coupled modules.
   - Refactor large use cases into smaller ones; introduce more explicit domain concepts.

4. **Extract microservices only when necessary**
   - Signs: different scaling profiles, team boundaries, or independent deployment needs.
   - Extract service around a stable domain boundary (e.g., `billing`, `identity`).
   - Keep contracts explicit (gRPC/HTTP APIs, well-versioned schemas).

5. **Keep architecture documentation updated**
   - ADRs (Architecture Decision Records) describing key decisions and tradeoffs.
   - High-level diagrams showing modules, ports, adapters, and service interactions.

---

## Documentation and Architecture Decision Records

Highly maintainable systems invest in docs that track both how and *why* things are built.

Include:

- **Docstrings + type hints** as immediate code-level documentation.
- **API docs** auto-generated from FastAPI/OpenAPI or Sphinx/MkDocs for public APIs.
- **Architecture Decision Records (ADRs)**: short markdown files capturing major decisions (e.g., "Why hexagonal architecture?", "Why FastAPI?").

Example ADR stub:

```markdown
# ADR-0001: Adopt Hexagonal Architecture

## Status
Accepted

## Context
We need a modular architecture that isolates business logic from frameworks and infrastructure.

## Decision
We standardize on hexagonal architecture:
- domain and use_cases are framework-agnostic
- external systems accessed via ports/adapters

## Consequences
Pros:
- easier testing
- easier to extract microservices later

Cons:
- more boilerplate up front
```

Keep ADRs in `docs/adr/` and reference them from `README.md` or `architecture.md`.

---

## Code Review Culture

Code review checklist:

- Follows architecture boundaries (no domain importing adapters).
- PEP 8 and tooling clean (no `ruff` or `mypy` errors).
- Tests cover new behavior and edge cases.
- Public APIs respect versioning and backward-compat rules.

Regular refactoring:

- Schedule time to pay down "design debt": split god classes, clarify boundaries, remove dead code.

---

## Migrating from Legacy to Clean Architecture

Many teams have a legacy "big ball of mud" they want to migrate toward the target architecture.

**Incremental migration strategies:**

- **Strangler fig pattern**: wrap legacy endpoints and gradually route new features to the new clean/hexagonal core while keeping the old code running.
- Extract domain concepts one by one into `domain/` and `use_cases/`, leaving adapters in front of the legacy DB schemas.
- Introduce ports for new boundaries as you go; legacy code may implement some ports until you replace it.

Rules:

- No "big bang" rewrites; always keep the system in a shippable state.
- Write tests around behavior in the legacy system before refactoring, to preserve semantics.

---

## Monorepo vs Multi-Repo and Modularization

- **Modular monolith in a single repo**:
  - Multiple Python packages inside `src/` (e.g., `app.orders`, `app.billing`), with clear boundaries and no circular imports.
  - Easier to refactor across module boundaries, simpler CI setup.
- **Polyrepo/microservices**:
  - One repo per service, each following the **same** architecture blueprint.

Tie it to DDD: each bounded context can be a Python package (or later a microservice) using the same clean architecture skeleton.

---

## Coding Standards and Checklists (Summary)

**Enforceable rules:**

- Every non-trivial module must have tests.
- Domain code must not import from adapters or frameworks.
- All new functions/classes must be type-hinted.
- No direct `requests` calls outside adapter modules.

**PR checklist:**

- [ ] Code respects module boundaries (domain ← use_cases ← interfaces/adapters).
- [ ] New endpoints follow API contract guidelines (versioning, error shape, pagination).
- [ ] Logging at INFO/WARN/ERROR is meaningful and not verbose.
- [ ] Tests added/updated; CI green.

---

## Engineering Habits

Daily habits compound faster than any single tool choice:

- Follow a consistent style guide (PEP 8 for Python) and enforce it with automatic
  formatters/linters (`ruff`, `black`) — never argue about style in review.
- Refactor continuously as you touch code, rather than waiting for a dedicated
  "cleanup sprint" that never gets scheduled.
- Measure before optimizing — see `09-performance-and-scalability.md`.
- Keep functions and modules focused; prefer explicit code over clever code.
- Review others' code regularly, not just when asked.
- Write tests alongside new features, not after.
- Automate repetitive tasks (scripts, CLI commands — see the CLI Tools section in
  `09-performance-and-scalability.md`).
- Treat compiler/linter/type-checker warnings as signals to investigate, not noise
  to suppress.

**Progression for building production LLM systems** (associate → senior engineer):

1. Clean Code (DRY, KISS, YAGNI, SOLID) — `01-design-principles-and-patterns.md`
2. Git workflows and code review — this file
3. Testing (unit, integration, end-to-end) — `05-testing-and-ci-cd.md`
4. API and database design — `07-api-design.md`, `13-database-best-practices.md`
5. Design patterns (Strategy, Factory, Adapter, Repository) — `01-design-principles-and-patterns.md`
6. Clean Architecture and DDD — `02-clean-architecture.md`, `08-ddd-and-data-modeling.md`
7. Distributed systems and cloud-native patterns — `11-distributed-systems.md`, `10-deployment-and-operations.md`
8. AI/LLM engineering patterns (RAG, agents, evaluation, observability) — `15-ai-llm-engineering-best-practices.md`
9. Performance optimization and security — `09-performance-and-scalability.md`, `06-configuration-logging-security.md`
10. System design and software architecture — synthesize all of the above

**Books worth reading:** Clean Code; Clean Architecture; The Pragmatic Programmer;
Design Patterns (GoF); Refactoring; Designing Data-Intensive Applications;
Domain-Driven Design.
