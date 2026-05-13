# Pydantic-Settings with Dynamic Configuration

## What This Is

A pattern for using `pydantic-settings` as the primary settings class while supporting dynamic values that are fetched at access time (not at import time). The problem: some config values (LLM model IDs, prompts) need to change at runtime without a restart. Pydantic's `@property` pattern makes these look like static fields to callers while hiding the S3/cache fetch behind the property.

---

## The Pattern

### 1. BaseSettings with Static + Dynamic Fields

```python
from pydantic_settings import BaseSettings
from pydantic import Field
from typing import Optional
import os
from pathlib import Path

class Settings(BaseSettings):
    # Static fields: read once at startup from env/file
    DATABASE_URL: Optional[str] = None
    AWS_REGION: str = "ap-south-1"
    ENVIRONMENT: str = "production"

    # Feature flags (static)
    ENABLE_POSTGRES_PERSISTENCE: bool = True
    ENABLE_MCP: bool = True
    ENABLE_PROMPT_CACHE: bool = False

    # Connection pool settings (static)
    POSTGRES_MAX_CONNECTIONS: int = 20
    POSTGRES_MIN_CONNECTIONS: int = 1
    POSTGRES_KEEPALIVES_IDLE: int = 30      # Critical for AWS NAT gateway
    POSTGRES_KEEPALIVES_INTERVAL: int = 10
    POSTGRES_KEEPALIVES_COUNT: int = 5

    # List field from comma-separated env var
    @property
    def MCP_BLOCKED_TOOLS(self) -> list[str]:
        raw = os.getenv("MCP_BLOCKED_TOOLS", "")
        return [t.strip() for t in raw.split(",") if t.strip()]

    # Dict field built from individual env vars (avoids JSON parsing in env)
    @property
    def MCP_SERVERS(self) -> dict:
        return {
            self.MCP_SERVER_NAME: {
                "url": self.MCP_SERVER_URL,
                "transport": self.MCP_SERVER_TRANSPORT,
                "headers": {
                    "Accept": self.MCP_SERVER_HEADER_ACCEPT,
                    "Content-Type": self.MCP_SERVER_HEADER_CONTENT_TYPE,
                }
            }
        }
    MCP_SERVER_NAME: str = ""
    MCP_SERVER_URL: str = ""
    MCP_SERVER_TRANSPORT: str = "streamable_http"
    MCP_SERVER_HEADER_ACCEPT: str = "application/json, text/event-stream"
    MCP_SERVER_HEADER_CONTENT_TYPE: str = "application/json"

    # Dynamic fields: fetched from S3 on each access (cached internally)
    @property
    def MODEL_ID(self) -> str:
        return get_config_manager().get_model_id_sync("MODEL_ID")

    @property
    def SYSTEM_PROMPT(self) -> str:
        return get_config_manager().get_prompt_sync("SYSTEM_PROMPT")

    # Case-insensitive boolean parsing (env vars often come as "True", "TRUE", "1")
    @property
    def DEBUG(self) -> bool:
        value = os.getenv("DEBUG", "false").lower().strip()
        return value in ("true", "1", "yes", "on")

    class Config:
        env_file = str(Path(__file__).resolve().parent.parent / ".env")
        env_file_encoding = "utf-8"
        extra = 'ignore'   # Ignore unknown env vars — critical for K8s injected vars

# Singleton
settings = Settings()
```

---

### 2. Key Decisions

**`extra = 'ignore'`**: In K8s environments, many system env vars are injected (HOSTNAME, POD_IP, etc.). Without `extra='ignore'`, pydantic-settings raises `ValidationError` on unknown fields.

**env_file fallback:** Load `.env` relative to the project root:
```python
env_path = Path(__file__).parent.parent / ".env"
if env_path.exists():
    load_dotenv(dotenv_path=env_path, override=False)
# override=False means existing env vars (from K8s) win over .env
```

**`override=False`:** Container environment variables should win over `.env` file. This prevents a stale `.env` that was accidentally left in the image from overriding K8s-injected secrets.

---

### 3. Type Coercion for Common Patterns

```python
class Settings(BaseSettings):
    # Avoid int(os.getenv(...) or "20") everywhere
    POSTGRES_MAX_CONNECTIONS: int = 20          # Pydantic coerces "20" → 20
    ENABLE_SOMETHING: bool = False              # Pydantic coerces "true"/"1" → True

    # For complex types, fall back to explicit parsing
    @property
    def MCP_BLOCKED_TOOLS(self) -> list[str]:
        raw = os.getenv("MCP_BLOCKED_TOOLS", "")
        return [t.strip() for t in raw.split(",") if t.strip()]
```

Pydantic handles `int`, `bool`, `float`, `Optional[str]` automatically from string env vars. Use `@property` only when the type requires custom parsing (comma-separated lists, computed dicts).

---

### 4. Health Check Method on Settings

```python
class Settings(BaseSettings):
    ...

    def get_configuration_status(self) -> dict:
        """Used by /health endpoint to report config system health."""
        s3_mgr = get_config_manager()
        cache_status = s3_mgr.get_cache_status()
        return {
            'status': 'healthy',
            'cache_status': cache_status,
            'environment': self.ENVIRONMENT,
        }
```

Putting health check logic on the Settings class makes it easy to test and avoids circular imports with the health endpoint.

---

### 5. Loading Sequence

```python
# In entry point (main.py), before any other imports that might read settings:
from dotenv import load_dotenv
from pathlib import Path

env_path = Path(__file__).parent.parent / ".env"
if env_path.exists():
    load_dotenv(dotenv_path=env_path, override=False)

# Now import settings — env vars are available
from app.config.config import settings
```

This guarantees `.env` is loaded before `Settings()` is instantiated (which reads env vars immediately).

---

## Why This Way

The naive approach puts `MODEL_ID = os.getenv("MODEL_ID", "default")` as a module-level constant. That means any change requires a restart. The `@property` on Settings makes it look identical to callers (`settings.MODEL_ID`) while fetching dynamically from S3.

`extra = 'ignore'` prevents the app from crashing in K8s where dozens of system env vars are injected that pydantic-settings doesn't know about.

`override=False` in `load_dotenv` is often forgotten — without it, your `.env` would override K8s secrets, which is backwards.

---

## Anti-Patterns Avoided

- **`int(os.getenv("X") or "10")`**: Scattered manual parsing, no type safety. Use pydantic field with default.
- **`override=True` in `load_dotenv`**: `.env` overrides secrets injected by K8s/Helm. Always `override=False`.
- **`extra = 'forbid'`**: Crashes on every K8s-injected env var that isn't in your Settings class.
- **Storing mutable collections as pydantic fields**: `MCP_BLOCKED_TOOLS: List[str]` parsed at import time can't be updated at runtime. Use `@property`.
- **No fallback for dynamic properties**: If S3 is unavailable, `settings.MODEL_ID` should return the env var or a hardcoded default — never raise.

---

## Replicate This Checklist

- [ ] Use `pydantic-settings BaseSettings`, not plain dataclass or dict
- [ ] Set `extra = 'ignore'` in inner `Config` class
- [ ] Load `.env` with `load_dotenv(override=False)` before instantiating Settings
- [ ] Use pydantic field types for simple coercion: `int`, `bool`, `Optional[str]`
- [ ] Use `@property` for: comma-separated lists, computed dicts, and dynamic (S3-backed) values
- [ ] Implement case-insensitive `DEBUG` property (env vars often come as "True", "TRUE", "1")
- [ ] Add `get_configuration_status()` method for health endpoint
- [ ] Make Settings a module-level singleton: `settings = Settings()` at bottom of config.py
- [ ] Import settings lazily in modules that might be imported before env loading completes
