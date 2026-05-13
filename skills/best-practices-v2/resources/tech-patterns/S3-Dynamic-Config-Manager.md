# S3 Dynamic Configuration Manager

## What This Is

A pattern for hot-reloading prompts and model configurations at runtime — without redeploying the service — by storing them in S3 and caching them locally with TTL. The problem: prompts and model IDs need to be tuned frequently in production LLM services. Rebuilding a Docker image for a prompt change is a 5-10 minute cycle. This pattern makes it a sub-second API call.

---

## The Pattern

### 1. Three-Level Fallback Chain

Every config value resolves via: `S3 → environment variable → hardcoded default`. None of the three levels should crash the app.

```python
async def get_config(config_type: str, key: str) -> str:
    # Level 1: in-memory cache (fast path, < 1ms)
    cached = cache.get_item(config_type, key)
    if cached:
        return cached.content

    # Level 2: S3 fetch
    try:
        value = await fetch_from_s3(s3_path_for(config_type, key))
        cache.set_item(config_type, key, ConfigurationItem(
            content=value, source='s3', last_updated=time.time(), ttl=cache_ttl
        ))
        return value
    except Exception as e:
        logger.warning(f"S3 fetch failed for {key}: {e}")

    # Level 3: environment variable
    env_value = os.getenv(key)
    if env_value:
        cache.set_item(config_type, key, ConfigurationItem(
            content=env_value, source='environment', last_updated=time.time(), ttl=cache_ttl
        ))
        return env_value

    # Level 4: hardcoded default
    default = DEFAULTS.get(config_type, {}).get(key, "")
    if default:
        cache.set_item(config_type, key, ConfigurationItem(
            content=default, source='default', last_updated=time.time(), ttl=cache_ttl
        ))
    return default
```

---

### 2. Thread-Safe In-Memory Cache with TTL

```python
from dataclasses import dataclass, field
from threading import RLock

@dataclass
class ConfigurationItem:
    content: str
    source: str  # 's3' | 'environment' | 'default' | 'api_update'
    last_updated: float
    ttl: float = 300.0  # 5 minutes

@dataclass
class S3ConfigCache:
    models: dict = field(default_factory=dict)
    prompts: dict = field(default_factory=dict)
    _lock: RLock = field(default_factory=RLock)

    def get_item(self, config_type: str, key: str,
                 allow_expired: bool = False) -> Optional[ConfigurationItem]:
        with self._lock:
            store = self.models if config_type == 'models' else self.prompts
            item = store.get(key)
            if not item:
                return None
            if allow_expired:
                return item  # Stale-while-revalidate
            if (time.time() - item.last_updated) < item.ttl:
                return item
            return None

    def set_item(self, config_type: str, key: str, item: ConfigurationItem):
        with self._lock:
            store = self.models if config_type == 'models' else self.prompts
            store[key] = item
```

**Why `allow_expired`:** The stale-while-revalidate pattern lets callers read old data while a background refresh is running, avoiding a cache stampede on TTL expiry.

---

### 3. Sync Wrapper for Sync Contexts

`pydantic-settings` `@property` methods run in sync context but need to call the async S3 manager. Use a thread-pool executor to bridge:

```python
def get_model_id_sync(self, model_type: str) -> str:
    """Sync access for use in @property on Settings class."""
    cached = self.cache.get_item('models', model_type, allow_expired=True)
    if cached:
        return cached.content

    # Run async fetch in a new event loop (sync context safe)
    try:
        loop = asyncio.get_event_loop()
        if loop.is_running():
            # We're inside an async context — use thread pool to avoid blocking
            import concurrent.futures
            with concurrent.futures.ThreadPoolExecutor() as pool:
                future = pool.submit(asyncio.run, self.get_model_id(model_type))
                return future.result(timeout=5.0)
        else:
            return loop.run_until_complete(self.get_model_id(model_type))
    except Exception as e:
        logger.warning(f"Sync fetch failed: {e}. Using fallback.")
        return os.getenv(model_type, DEFAULTS['models'].get(model_type, ''))
```

---

### 4. Pydantic Settings with Dynamic @property

```python
from pydantic_settings import BaseSettings

class Settings(BaseSettings):
    # Static settings (read once from env at startup)
    DATABASE_URL: Optional[str] = None
    AWS_REGION: str = "ap-south-1"

    # Dynamic settings (fetched from S3 each time, cached internally)
    @property
    def GREET_MODEL_ID(self) -> str:
        s3_mgr = get_s3_config_manager()
        return s3_mgr.get_model_id_sync("GREET_MODEL_ID")

    @property
    def SYSTEM_PROMPT(self) -> str:
        s3_mgr = get_s3_config_manager()
        return s3_mgr.get_prompt_sync("SYSTEM_PROMPT")

    class Config:
        env_file = ".env"
        extra = 'ignore'

settings = Settings()
```

---

### 5. Startup Warmup (Avoid Cold-Start Latency)

Populate the cache before serving requests so the first user doesn't wait for S3 fetches:

```python
async def warmup_cache(critical_only: bool = False):
    results = {"loaded": [], "failed": [], "skipped": []}
    start = time.time()

    config_keys = CRITICAL_KEYS if critical_only else ALL_CONFIG_KEYS

    for config_type, key in config_keys:
        try:
            await get_config(config_type, key)
            results["loaded"].append(key)
        except Exception as e:
            logger.warning(f"Warmup failed for {key}: {e}")
            results["failed"].append(key)

    results["warmup_time"] = time.time() - start
    return results
```

---

### 6. Atomic S3 Update + Cache Invalidation

When an admin updates a prompt, write to S3 then update the cache immediately — don't wait for TTL expiry:

```python
async def update_s3_configuration(config_type: str, key: str, content: str) -> bool:
    s3_path = PATHS[config_type][key]

    try:
        s3_client.put_object(
            Bucket=self.bucket_name,
            Key=s3_path,
            Body=content.encode('utf-8'),
            ContentType='text/plain',
        )
        logger.info(f"Written to S3: {s3_path}")

        # Update cache immediately — don't wait for TTL
        self.cache.set_item(config_type, key, ConfigurationItem(
            content=content,
            source='s3',
            last_updated=time.time(),
            ttl=self.cache_ttl
        ))
        return True
    except Exception as e:
        logger.error(f"Failed to update S3: {e}")
        return False
```

**Why update cache immediately:** S3's eventual consistency model means reading back from S3 right after a write might return the old value. Write what you know you put there.

---

### 7. S3 Path Convention

```
config/
  models/
    GREET_USER_MODEL_ID.txt
    INTENT_ROUTER_MODEL_ID.txt
    RESPONSE_GENERATOR_MODEL_ID.txt
  prompts/
    INTENT_CLASSIFICATION.txt
    SYSTEM_PROMPT.txt
    GREETING_PROMPT.txt
```

Each file contains only the value (model ID string or prompt text) — no JSON wrapping. S3 versioning can be enabled for audit trail.

---

### 8. Admin API Endpoints

Expose CRUD endpoints for runtime config management:

```python
@app.get("/config/models")           # List all with cache status
@app.get("/config/models/{type}")    # Get specific model ID
@app.put("/config/models/{type}")    # Update model ID
@app.get("/config/prompts/{type}")   # Get specific prompt
@app.put("/config/prompts/{type}")   # Update prompt
@app.post("/config/refresh")         # Force cache invalidation + reload
@app.post("/config/initialize")      # Create S3 structure with defaults
@app.get("/config/audit")            # Show cache age, source for each key
```

**Validation on PUT:**
- Model IDs: only alphanumeric + `-.:_/` characters
- Prompts: max 50KB, reject `<script>`, `javascript:`, `eval(`, `exec(`
- Always store original value for rollback logging

---

## Why This Way

The alternative is baking prompts into environment variables or Docker images. Environment variables require a pod restart to change. Docker image changes require a build and deploy. For LLM services where prompts are tuned frequently (multiple times per day during early production), this is too slow.

S3 as a backing store gives you an HTTP API, versioning, IAM-based access control, and 11-nines durability without a database dependency. The TTL cache means S3 is not hit on every request.

---

## Anti-Patterns Avoided

- **Reading from S3 on every LLM call**: Adds 20-100ms of latency and costs money per request.
- **Cache without TTL**: Stale config is served forever unless you restart the pod.
- **Writing to cache after reading from S3 (not immediately after write)**: Breaks on S3 eventual consistency — you might cache the old value.
- **No fallback from S3**: If S3 is unavailable at startup, the entire service fails.
- **Storing prompts as JSON in S3**: Adds parsing overhead and encoding escaping bugs. Plain text is simpler.

---

## Replicate This Checklist

- [ ] Define S3 path convention: `config/{type}/{key}.txt`, one file per config value
- [ ] Implement three-level fallback: S3 → env var → hardcoded default
- [ ] Use `threading.RLock` in the cache (not asyncio.Lock — may run in sync contexts)
- [ ] Implement `get_item(allow_expired=True)` for stale-while-revalidate
- [ ] Add `get_model_id_sync()` wrapper for sync property access
- [ ] Warm up cache at lifespan startup with `critical_only=False`
- [ ] After S3 write, update cache immediately without re-reading
- [ ] Expose `/config/refresh` endpoint to force cache invalidation on demand
- [ ] Add `/config/audit` endpoint showing source and age for each cached key
- [ ] Enable S3 bucket versioning for a free audit trail
