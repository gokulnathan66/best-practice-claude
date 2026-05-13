# AWS Bedrock Async Client Patterns

## What This Is

Patterns for calling AWS Bedrock (Claude via Converse API) from an async Python service without hitting NAT gateway idle timeouts, "too many connections" throttling, or stale connection errors. The key insight: create a new aiobotocore client per API call using `async with`, which costs nearly nothing and eliminates all connection lifecycle problems.

---

## The Pattern

### 1. Per-Request Client via aiobotocore (No Persistent Client)

```python
import asyncio
from aiobotocore.session import get_session as get_aio_session
from aiobotocore.config import AioConfig

_aio_session = get_aio_session()  # Session is safe to share; clients are not

_aio_config = AioConfig(
    read_timeout=30,
    connect_timeout=5,
    retries={'max_attempts': 0, 'mode': 'adaptive'},  # Disable botocore retries; handle manually
)

# Semaphore prevents "Too many connections" from AWS
_bedrock_semaphore = asyncio.Semaphore(10)  # Max concurrent Bedrock calls

async def call_bedrock(request_kwargs: dict) -> dict:
    async with _bedrock_semaphore:
        async with _aio_session.create_client(
            'bedrock-runtime',
            region_name=AWS_REGION,
            config=_aio_config,
        ) as client:
            return await client.converse(**request_kwargs)
```

**Why per-request:** AWS NAT gateways drop idle TCP connections after 350 seconds. Any client held across requests will get a broken pipe on the next call after idling. Per-request clients live only as long as the API call — no state, no staleness.

**Why `max_attempts=0`:** Botocore's built-in retries don't log, don't obey your backoff, and hide the real error. Set to 0 and implement your own retries with proper logging.

---

### 2. Retry with Explicit Logging

```python
_CONN_ERROR_KEYWORDS = frozenset([
    "connection", "broken pipe", "reset by peer",
    "eof", "timeout", "remotedisconnected", "endpointconnection",
])

async def converse_with_retry(request_kwargs: dict, max_retries: int = 3) -> dict:
    last_exc = None

    for attempt in range(1, max_retries + 1):
        try:
            async with _bedrock_semaphore:
                async with _aio_session.create_client(
                    'bedrock-runtime',
                    region_name=AWS_REGION,
                    config=_aio_config,
                ) as client:
                    return await client.converse(**request_kwargs)

        except Exception as e:
            last_exc = e
            err_str = str(e).lower()
            is_conn = any(k in err_str for k in _CONN_ERROR_KEYWORDS)

            logger.warning(f"Bedrock attempt {attempt}/{max_retries} failed | "
                          f"conn_error={is_conn} | {type(e).__name__}: {str(e)[:200]}")

            if attempt < max_retries:
                await asyncio.sleep(1.0 * attempt)  # Linear backoff

    raise last_exc
```

---

### 3. Prompt Caching via cachePoint Blocks

Bedrock Converse API supports prompt caching (Claude models only) via `cachePoint` blocks in the system prompt. The system parameter is a list of content blocks — place the `cachePoint` block after the text block to cache everything before it.

```python
def build_system_blocks(prompt: str, enable_cache: bool, model_id: str) -> list:
    if not enable_cache or not model_supports_prompt_caching(model_id):
        return [{"text": prompt}]

    # Minimum token requirements vary by model:
    # Claude 3.5 Haiku: 2048 tokens for system
    # Claude 3 Sonnet/Opus: 1024 tokens for system
    estimated_tokens = len(prompt) // 4
    min_required = get_min_cache_tokens(model_id)

    if estimated_tokens < min_required:
        logger.warning(f"Prompt too short for caching: ~{estimated_tokens} tokens "
                      f"(need {min_required}+). Caching disabled.")
        return [{"text": prompt}]

    return [
        {"text": prompt},                     # Content to cache
        {"cachePoint": {"type": "default"}}   # Cache checkpoint marker
    ]
```

**Reading cache metrics from response:**
```python
usage = response.get("usage", {})
cache_read = usage.get("cacheReadInputTokens", 0)
cache_write = usage.get("cacheWriteInputTokens", 0)

if cache_read > 0:
    logger.info(f"CACHE HIT: {cache_read} tokens read from cache")
elif cache_write > 0:
    logger.info(f"CACHE WRITE: {cache_write} tokens written to cache")
```

---

### 4. Message Validation for Converse API

Bedrock has strict message ordering rules that cause cryptic errors if violated:

```python
def validate_messages(messages: list, has_tools: bool = False) -> list:
    if not messages:
        return messages

    cleaned = messages.copy()

    # Rule 1: First message must be user (not assistant)
    while cleaned and cleaned[0].get("role") == "assistant":
        logger.warning("Removing leading assistant message")
        cleaned.pop(0)

    # Rule 2: When using tools, last message cannot be assistant (no pre-filling)
    if has_tools:
        while cleaned and cleaned[-1].get("role") == "assistant":
            logger.warning("Removing trailing assistant message (tools active)")
            cleaned.pop(-1)

    return cleaned
```

---

### 5. Model-Specific Inference Config

Some Claude models (Haiku family) reject `topP` alongside `temperature`:

```python
HAIKU_MODELS = ["claude-3-5-haiku", "claude-haiku-4-5", "global.anthropic.claude-haiku-4-5"]

def get_inference_config(model_id: str, temperature: float = 0.4,
                          top_p: float = None, max_tokens: int = 1200) -> dict:
    is_haiku = any(m in model_id.lower() for m in HAIKU_MODELS)

    config = {"temperature": temperature, "maxTokens": max_tokens}
    if not is_haiku and top_p is not None:
        config["topP"] = top_p

    return config
```

---

### 6. Multi-Turn Tool Use Loop

```python
async def handle_tool_conversation(initial_response, messages, request_kwargs,
                                   max_iterations=4) -> dict:
    all_tool_calls = []
    current_messages = messages.copy()

    content_blocks = initial_response["output"]["message"].get("content", [])

    for _ in range(max_iterations):
        tool_uses = [b["toolUse"] for b in content_blocks if "toolUse" in b]
        text = next((b["text"] for b in content_blocks if "text" in b), "")

        if not tool_uses:
            return {"text": text, "tool_calls": all_tool_calls}

        # Append assistant turn
        current_messages.append({"role": "assistant", "content": content_blocks})

        # Execute tools + gather results
        tool_results = []
        for tool_use in tool_uses:
            result = await execute_tool(tool_use["name"], tool_use["input"])
            all_tool_calls.append({"name": tool_use["name"], "result": result})
            tool_results.append({
                "toolResult": {
                    "toolUseId": tool_use["toolUseId"],
                    "content": [{"text": str(result)}]
                }
            })

        # Append user turn with tool results
        current_messages.append({"role": "user", "content": tool_results})

        request_kwargs["messages"] = current_messages
        response = await converse_with_retry(request_kwargs)
        content_blocks = response["output"]["message"].get("content", [])

    return {"text": text, "tool_calls": all_tool_calls}
```

---

### 7. Token Tracking

Track every call for cost visibility:

```python
from dataclasses import dataclass

@dataclass
class BedrockCallInfo:
    call_id: int
    node_name: str
    model_id: str
    input_tokens: int
    output_tokens: int
    cache_read_tokens: int
    cache_write_tokens: int
    latency_ms: int
    success: bool

# Use a simple in-memory list or push to Prometheus counters
bedrock_token_usage.labels(model_id=model_id, token_type="input").inc(input_tokens)
bedrock_token_usage.labels(model_id=model_id, token_type="cache_read").inc(cache_read_tokens)
```

---

## Why This Way

The alternative — a long-lived boto3 client — silently breaks after 350 seconds of idle time on AWS infrastructure with NAT gateways (common in VPC-based EKS deployments). The break manifests as `BrokenPipeError` or `RemoteDisconnected` on the first call after idle, which is extremely confusing to debug.

New Relic's Python agent (v10.17+) automatically instruments aiobotocore calls without any manual instrumentation, making `async with create_client(...)` the right choice for observability too.

---

## Anti-Patterns Avoided

- **Reusing a single boto3 client**: Breaks silently after NAT gateway idle timeout (350s on AWS).
- **`asyncio.get_event_loop().run_in_executor(executor, boto3_call)`**: Forces sync Bedrock calls onto a thread pool, blocking workers. Use aiobotocore natively.
- **Enabling botocore retries (`max_attempts > 0`) alongside custom retries**: Double retries produce exponential backoff you didn't intend and hide which layer is retrying.
- **Not checking `cacheReadInputTokens` / `cacheWriteInputTokens`**: You can't tell if prompt caching is working without reading these fields.
- **Passing both `temperature` and `topP` to Haiku models**: Causes `ValidationException` at runtime. Always check model compatibility.

---

## Replicate This Checklist

- [ ] Use `get_aio_session()` once at module level; create client per-call via `async with`
- [ ] Set `AioConfig(retries={'max_attempts': 0})` and implement manual retry with logging
- [ ] Create `asyncio.Semaphore(N)` where N = max concurrent Bedrock connections (10 is safe default)
- [ ] Validate messages: first must be `user`, no trailing `assistant` when tools are active
- [ ] Check model compatibility before including `topP` in inference config
- [ ] For prompt caching: build `[{"text": prompt}, {"cachePoint": {"type": "default"}}]` system blocks
- [ ] Check `cacheReadInputTokens` and `cacheWriteInputTokens` in response `usage`
- [ ] Track token usage (input + output + cache) per model per node via Prometheus or custom tracker
- [ ] Use `max_iterations` guard in tool use loop — never infinite
- [ ] Disable botocore retries; own your retry logic
