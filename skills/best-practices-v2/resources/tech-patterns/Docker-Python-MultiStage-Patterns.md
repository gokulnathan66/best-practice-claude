# Docker Multi-Stage Python Patterns

## What This Is

A multi-stage Docker build for Python services that use heavy ML dependencies (torch, transformers, sentence-transformers) with CPU-only wheels, `uv` for fast dependency installation, and a non-root runtime image. The naive single-stage build with pip produces 4–8 GB images and runs as root.

---

## The Pattern

### 1. Two-Stage Build: builder + runtime

```dockerfile
# Stage 1: builder — has build tools, dev headers, uv
FROM python:3.11-slim AS builder

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

# Build-time system deps
RUN apt-get update && apt-get install -y \
    build-essential libpq-dev libssl-dev libffi-dev \
    python3-dev curl git pkg-config \
    && rm -rf /var/lib/apt/lists/*

# uv is faster than pip for large dependency trees
RUN pip install --no-cache-dir uv

WORKDIR /app
COPY requirements.txt ./

# Force CPU-only PyTorch (no CUDA, saves ~3GB)
RUN echo "torch==2.4.0+cpu" > constraints.txt && \
    echo "torchvision==0.19.0+cpu" >> constraints.txt

RUN uv pip install --system \
    --no-cache-dir \
    --compile-bytecode \
    --constraint constraints.txt \
    --extra-index-url https://download.pytorch.org/whl/cpu \
    --index-strategy unsafe-best-match \
    -r requirements.txt

# Stage 2: runtime — minimal image, no build tools
FROM python:3.11-slim AS runtime

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

# Runtime-only system deps (libpq5, not libpq-dev)
RUN apt-get update && apt-get install -y \
    libpq5 curl libgomp1 \
    && rm -rf /var/lib/apt/lists/*

# Non-root user
RUN useradd --create-home --shell /bin/bash --uid 1000 appuser

# Copy site-packages from builder (not the build tools)
COPY --from=builder /usr/local/lib/python3.11/site-packages /usr/local/lib/python3.11/site-packages
COPY --from=builder /usr/local/bin /usr/local/bin

WORKDIR /app

# Copy app code with ownership
COPY --chown=appuser:appuser app ./app

# Verify critical files are present — fail build if missing
RUN test -f /app/app/main.py || (echo "ERROR: app/main.py missing!" && exit 1)

RUN mkdir -p /app/logs && chown -R appuser:appuser /app

USER appuser

EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=30s --start-period=5s --retries=3 \
    CMD curl -f http://localhost:8000/health || exit 1

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000", "--workers", "4"]
```

---

### 2. CPU-Only PyTorch Constraint File

If your service uses `sentence-transformers` or `flagembedding` for local embedding, you still need PyTorch — but not CUDA. GPU wheels are 2-4x larger.

```dockerfile
RUN echo "torch==2.4.0+cpu" > constraints.txt && \
    echo "torchvision==0.19.0+cpu" >> constraints.txt

RUN uv pip install --system \
    --constraint constraints.txt \
    --extra-index-url https://download.pytorch.org/whl/cpu \
    --index-strategy unsafe-best-match \  # Resolves typing-extensions conflicts
    -r requirements.txt
```

`--index-strategy unsafe-best-match` is needed when PyPI and the PyTorch index have conflicting versions of shared dependencies (`typing-extensions`, `numpy`). Without it, uv may fail to resolve.

---

### 3. Non-Root User Pattern

```dockerfile
# Create before COPY so chown works in one step
RUN useradd --create-home --shell /bin/bash --uid 1000 appuser

# COPY with --chown runs as root but sets ownership in one layer
COPY --chown=appuser:appuser app ./app

# Create directories as root, then hand off
RUN mkdir -p /app/logs && chown -R appuser:appuser /app

# Switch to non-root last
USER appuser
```

**Why uid 1000:** Some K8s security policies require a specific UID. Using 1000 is conventional and avoids conflicts with most base image users.

---

### 4. Build Verification Step

```dockerfile
RUN ls -la /app/app/ && \
    test -f /app/app/main.py || \
    (echo "ERROR: app/main.py not found! Build failed." && exit 1)
```

This catches COPY path mistakes (e.g., missing trailing slash in `COPY app/ ./app`) at build time instead of runtime.

---

### 5. Layer Caching: requirements first, code second

```dockerfile
COPY requirements.txt ./          # Layer 1: deps (rarely changes)
RUN uv pip install ...            # Layer 2: installs (cached if requirements.txt unchanged)
COPY --chown=appuser:appuser app ./app  # Layer 3: app code (changes often)
```

Never `COPY . .` before the `RUN pip install` step — that invalidates the cache on every code change.

---

### 6. Runtime ENV Pattern

```dockerfile
# Declare expected env vars in Dockerfile for documentation
# Actual values come from K8s secrets / Helm values at runtime
ENV ENABLE_POSTGRES_PERSISTENCE=$ENABLE_POSTGRES_PERSISTENCE
ENV DATABASE_URL=$DATABASE_URL
ENV AWS_REGION=$AWS_REGION
```

These `ENV` declarations in the Dockerfile serve as documentation of what the container expects. The values are injected by Docker Compose, Helm, or the runtime environment — not baked in.

---

### 7. Workers Configuration

```dockerfile
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000", "--workers", "4"]
```

4 workers is appropriate for CPU-bound async workloads on a 2-4 vCPU node. For GPU or heavily I/O-bound workloads, 1 worker per pod (let K8s scale horizontally) is better. Never use `--reload` in production images.

---

### 8. Makefile Integration

```makefile
server:
    cd app/ && PYTHONPATH=.. uvicorn main:app --host 0.0.0.0 --port 8000 --workers 4

dev:
    cd app/ && PYTHONPATH=.. uvicorn main:app --host 0.0.0.0 --port 8000 --reload

docker-up:
    docker-compose up -d

docker-rebuild:
    docker-compose down && docker-compose up --build -d

health-check:
    curl -f http://localhost:8000/health || echo "Server not responding"

postgres-docker:
    docker run --name myapp-postgres \
        -e POSTGRES_PASSWORD=devpassword \
        -e POSTGRES_USER=admin \
        -e POSTGRES_DB=myapp \
        -p 5432:5432 -d postgres:16
```

---

## Why This Way

**Multi-stage:** The builder stage installs gcc, libpq-dev, and Python dev headers — none of which are needed at runtime. Multi-stage reduces final image size by 60-70% and removes attack surface.

**CPU-only PyTorch:** CUDA-capable PyTorch wheels are 2-4 GB. If you're doing inference in the embedding stage but running on a CPU-only K8s node (common for support bots), you'll be pulling 3 unnecessary gigabytes on every pod startup.

**uv over pip:** For large dependency trees (langchain + torch + sentence-transformers), uv is 10-100x faster than pip and resolves conflicts more reliably.

---

## Anti-Patterns Avoided

- **Single-stage build**: Ships build-essential, gcc, libpq-dev into production — wasted space and security risk.
- **`COPY . .` before pip install**: Invalidates dependency cache on every code change. A 3-minute build becomes unavoidable.
- **Root user in production**: Many K8s admission controllers reject containers running as root. Also violates principle of least privilege.
- **No HEALTHCHECK**: K8s relies on `/health` for readiness/liveness; Docker Compose uses HEALTHCHECK. Without it, unhealthy containers receive traffic.
- **CUDA PyTorch on CPU nodes**: Results in a 3+ GB image, slow pulls, and identical behavior to the CPU wheel.
- **`--no-verify` or `--no-gpg-sign` flags**: Never skip build integrity checks.

---

## Replicate This Checklist

- [ ] Use two stages: `FROM ... AS builder` and `FROM ... AS runtime`
- [ ] Install `uv` in builder: `pip install --no-cache-dir uv`
- [ ] `COPY requirements.txt ./` before `RUN uv pip install` to leverage layer cache
- [ ] Add CPU-only torch constraint if using ML embedding locally
- [ ] Set `--index-strategy unsafe-best-match` for mixed PyPI + PyTorch index installs
- [ ] Runtime stage: copy only `site-packages` and `bin`, not build tools
- [ ] Create non-root user with fixed UID (`useradd --uid 1000 appuser`)
- [ ] `COPY --chown=appuser:appuser` to set ownership in one layer
- [ ] Add `RUN test -f /app/app/main.py || exit 1` verification step
- [ ] Add `HEALTHCHECK` pointing at `/health` with `--start-period=5s`
- [ ] Never use `--reload` in CMD; use `--workers 4` for production
- [ ] Document expected env vars with `ENV VAR=$VAR` declarations (actual values from runtime)
