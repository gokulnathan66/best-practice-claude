# Deployment and Operations

---

## Kubernetes-Friendly Service Design

Even if you don't describe full K8s YAML, add guidance for being "orchestration-friendly".

**Key points:**

- **Stateless app containers**: no local disk assumptions for durable state; use DBs, object storage, or caches.
- Implement **graceful shutdown**: handle SIGTERM, stop accepting new work, finish in-flight requests before exit.
- Expose **health endpoints**:
  - `/healthz` (liveness): minimal check to say "process is alive".
  - `/readyz` (readiness): verifies DB, queues, critical dependencies.

FastAPI-style health endpoints:

```python
from fastapi import FastAPI

app = FastAPI()
is_ready = False

@app.on_event("startup")
async def startup():
    global is_ready
    # init connections, warm caches, etc.
    is_ready = True

@app.get("/healthz")
async def healthz():
    return {"status": "ok"}

@app.get("/readyz")
async def readyz():
    if not is_ready:
        return {"status": "starting"}, 503
    # optionally check DB/ping dependencies
    return {"status": "ready"}
```

This lets K8s do rolling updates, blue-green, and canary safely using probes.

---

## Deployment Strategies: Blue-Green and Canary

**Blue-green:**

- Two identical environments (blue = current, green = new).
- Deploy new version to green, run smoke and regression checks.
- Flip traffic from blue to green (e.g., via load balancer or service mesh).
- If problems occur, flip back to blue (simple rollback).

**Canary:**

- Route a small percentage of traffic to the new version and ramp up gradually if metrics look good.

Tie deployment strategy to:

- **Backwards-compatible changes**: because both versions may run simultaneously, DB schema and APIs must be compatible across versions during rollout.
- **Feature flags complement canaries**: can enable a new behavior for a subset of users even within one deployment.

At an infra level, this is typically handled by Kubernetes + Ingress/ServiceMesh or cloud load balancers; your app just needs **idempotent, stateless** behavior and clean startup/shutdown.

---

## Observability: SLOs and Dashboards

Tie observability to **service-level objectives** (SLOs):

- Example SLOs:
  - Availability: 99.9% of requests succeed (no 5xx) per month.
  - Latency: 95% of requests complete under 300 ms.
- Build dashboards and alerts based on these; keep them in repo as JSON/YAML definitions where possible (e.g., Grafana dashboards as code).

---

## Operational Runbooks

For each SLO violation or key alert, document:

- Typical causes.
- Diagnostic commands/queries.
- Mitigation steps.
- When to escalate.

This makes the system not only well-architected but also runable by on-call engineers.

Suggested `docs/` folder:

```text
docs/
  architecture.md        # core principles, clean architecture, patterns
  api-design.md          # REST, versioning, idempotency, rate limiting
  security.md            # secrets, auth, multi-tenancy, hardening
  operations.md          # logging, observability, K8s, deployments
  data-modeling.md       # migrations, history, auditing, soft deletes
  testing-and-ci.md      # pyramid, tools, CI/CD, contract tests
  adr/
    0001-hexagonal-architecture.md
```

---

## Chaos, Failure Injection, and Incident Response

To harden the system further, invest in *intentional* failure:

- **Chaos testing**: in non-prod environments, randomly kill pods, degrade DB, inject latency to ensure graceful behavior.
- **Fault injection at code level**: feature flags for "force DB error" or "force payment timeout" in staging, to test resilience logic.

**Incident preparedness:**

- Document runbooks: common failures, how to detect them (dashboards/alerts), and steps to mitigate.
- Standardize post-incident reviews: what failed, where tests/monitoring missed it, and what code/process changes you'll make.
