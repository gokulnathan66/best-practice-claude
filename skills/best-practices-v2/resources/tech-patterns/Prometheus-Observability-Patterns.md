# Prometheus Observability Patterns for LLM Services

## What This Is

A structured approach to defining Prometheus metrics for AI/LLM services that makes dashboards and alerts actually useful. The problem with naive metric setups is either too few metrics (you can't debug production issues) or too many with no structure (impossible to find what you need). This pattern organizes metrics by layer and adds business KPIs alongside technical metrics.

---

## The Pattern

### 1. Layer-Based Metric Namespacing

Group metrics by system layer. Use consistent naming: `{layer}_{entity}_{type}`.

```
langgraph_*      → graph execution (node latency, sessions, errors)
bedrock_*        → LLM API calls (latency, tokens, cache hits)
postgres_*       → connection pool (size, active, waiting, query latency)
qdrant_*         → vector search (search latency, results count, collection size)
mcp_*            → tool calls (executions, latency, errors, available count)
s3_*             → config cache (loads, hits, misses, age)
intent_*         → routing layer (classification latency, distribution, confidence)
conversation_*   → conversation lifecycle (duration, summarization count)
faq_*            → retrieval (hit rate)
queries_*        → business KPIs (per customer, per shipment)
```

---

### 2. Core Metric Definitions

```python
from prometheus_client import Counter, Histogram, Gauge

# LangGraph layer
langgraph_node_executions = Counter(
    'langgraph_node_executions_total',
    'Node execution count',
    ['node_name', 'status']  # status: success | error
)

langgraph_node_latency = Histogram(
    'langgraph_node_latency_seconds',
    'Node execution time',
    ['node_name'],
    buckets=[0.01, 0.05, 0.1, 0.25, 0.5, 1.0, 2.5, 5.0, 10.0]
)

langgraph_graph_latency = Histogram(
    'langgraph_graph_latency_seconds',
    'End-to-end graph execution time',
    buckets=[0.1, 0.5, 1.0, 2.0, 5.0, 10.0, 30.0, 60.0]
)

# Bedrock/LLM layer
bedrock_api_calls = Counter(
    'bedrock_api_calls_total',
    'Bedrock API call count',
    ['model_id', 'node_name', 'call_type', 'status']
)

bedrock_token_usage = Counter(
    'bedrock_tokens_total',
    'Token consumption',
    ['model_id', 'token_type']  # token_type: input | output | cache_read | cache_write
)

bedrock_cache_hits = Counter('bedrock_cache_hits_total', 'Prompt cache hits', ['model_id'])
bedrock_cache_misses = Counter('bedrock_cache_misses_total', 'Prompt cache misses', ['model_id'])

# Connection pool layer
postgres_pool_active = Gauge('postgres_pool_active_connections', 'Active DB connections')
postgres_pool_available = Gauge('postgres_pool_available_connections', 'Available connections')
postgres_pool_waiting = Gauge('postgres_pool_waiting_connections', 'Waiting requests')

# Tool layer
mcp_tool_executions = Counter(
    'mcp_tool_executions_total',
    'MCP tool invocations',
    ['tool_name', 'status']
)
mcp_tool_latency = Histogram(
    'mcp_tool_latency_seconds', 'Tool execution time',
    ['tool_name'],
    buckets=[0.1, 0.5, 1.0, 2.0, 5.0, 10.0, 30.0]
)
mcp_tools_available = Gauge('mcp_tools_available', 'Available tool count')
mcp_tools_blocked = Gauge('mcp_tools_blocked', 'Blocked tool count')

# Business KPI layer
queries_per_customer = Counter('queries_per_customer_total', 'Queries by customer', ['customer_id'])
queries_per_shipment = Counter('queries_per_shipment_total', 'Queries by shipment', ['shipment_id'])
faq_hit_rate = Counter('faq_hits_total', 'FAQ retrieval outcomes', ['has_results'])
active_conversations = Gauge('active_conversations', 'Concurrent conversations')
```

---

### 3. Histogram Bucket Selection

Don't use default buckets. Choose buckets that match your actual distribution:

```python
# Fast operations (embedding, cache reads): sub-millisecond to 500ms
FAST_BUCKETS = [0.001, 0.005, 0.01, 0.05, 0.1, 0.25, 0.5, 1.0]

# LLM API calls: 100ms to 60s
LLM_BUCKETS = [0.1, 0.5, 1.0, 2.0, 5.0, 10.0, 30.0, 60.0]

# End-to-end graph: 100ms to 60s
GRAPH_BUCKETS = [0.1, 0.5, 1.0, 2.0, 5.0, 10.0, 30.0, 60.0]

# DB queries: sub-millisecond to 5s
DB_BUCKETS = [0.001, 0.005, 0.01, 0.05, 0.1, 0.5, 1.0, 5.0]

# Conversation duration: minutes to hours
CONVERSATION_BUCKETS = [60, 300, 600, 1800, 3600, 7200, 14400]
```

---

### 4. Auto-Instrumentation for HTTP Metrics

Use `prometheus-fastapi-instrumentator` instead of manual route timing:

```python
from prometheus_fastapi_instrumentator import Instrumentator

# Add before route registration
instrumentator = Instrumentator(
    should_group_status_codes=False,      # Keep 200/404/500 separate
    should_ignore_untemplated=True,       # Skip unmatched routes (404s from scanners)
    should_instrument_requests_inprogress=True,
    excluded_handlers=["/metrics", "/health", "/health/mcp-tools"],
)
instrumentator.instrument(app).expose(app, endpoint="/metrics")
```

This automatically instruments: request rate, latency (histogram), request size, response size, concurrent requests — for every route.

---

### 5. Instrument Business Events (Not Just Infrastructure)

Track business outcomes alongside infrastructure metrics:

```python
# In route handler after successful response
if customer_id:
    queries_per_customer.labels(customer_id=customer_id).inc()

has_faq = len(faq_results) > 0
faq_hit_rate.labels(has_results='true' if has_faq else 'false').inc()

if has_faq:
    responses_with_sources.inc()
else:
    responses_without_sources.inc()

# Track active conversations with inc/dec pattern
active_conversations.inc()
try:
    result = await process_chat(...)
finally:
    active_conversations.dec()
```

---

### 6. Background Metrics Updater

Some metrics (pool size, Qdrant collection size) can't be pushed by the request path. Use a background task:

```python
class MetricsUpdater:
    def __init__(self, db_pool_manager, qdrant_client):
        self.db_pool_manager = db_pool_manager
        self.qdrant_client = qdrant_client
        self._task: Optional[asyncio.Task] = None

    async def start(self, interval: int = 30):
        self._task = asyncio.create_task(self._update_loop(interval))

    async def stop(self):
        if self._task:
            self._task.cancel()
            try:
                await self._task
            except asyncio.CancelledError:
                pass

    async def _update_loop(self, interval: int):
        while True:
            try:
                await self._update_db_metrics()
                await self._update_qdrant_metrics()
            except Exception as e:
                logger.warning(f"Metrics update failed: {e}")
            await asyncio.sleep(interval)

    async def _update_db_metrics(self):
        if self.db_pool_manager and self.db_pool_manager.is_initialized:
            stats = self.db_pool_manager.get_stats()
            postgres_pool_active.set(stats.get('active', 0))
            postgres_pool_available.set(stats.get('available', 0))
            postgres_pool_waiting.set(stats.get('waiting', 0))
```

---

### 7. Cache Metrics for Bedrock Prompt Caching

```python
# After each Bedrock call:
usage = response.get("usage", {})
cache_read = usage.get("cacheReadInputTokens", 0)
cache_write = usage.get("cacheWriteInputTokens", 0)

if cache_read > 0:
    bedrock_cache_hits.labels(model_id=model_id).inc()
    bedrock_token_usage.labels(model_id=model_id, token_type="cache_read").inc(cache_read)
else:
    bedrock_cache_misses.labels(model_id=model_id).inc()

if cache_write > 0:
    bedrock_token_usage.labels(model_id=model_id, token_type="cache_write").inc(cache_write)
```

This lets you build a dashboard that shows prompt cache effectiveness as `cache_hits / (cache_hits + cache_misses)`.

---

## Why This Way

Random metric naming makes dashboards impossible to build systematically. When all metrics follow `{layer}_{entity}_{unit}`, you can write Prometheus queries without hunting for metric names.

Business KPI metrics (queries per customer, FAQ hit rate) live in the same system as technical metrics, so a single Grafana dashboard can show both "p99 latency" and "FAQ hit rate today" without switching tools.

---

## Anti-Patterns Avoided

- **Default Histogram buckets**: Prometheus defaults go up to 10 seconds with coarse resolution. For a service where 90% of requests complete in 2s, you need buckets between 0.1s–5s.
- **No label on error counters**: `errors_total` tells you nothing. `errors_total{node_name, error_type}` tells you which node and why.
- **High-cardinality labels**: `customer_id` as a label is fine for counters (low write rate). Don't use user_id as a histogram label — that would create millions of time series.
- **Missing business metrics**: Technical metrics tell you the system is slow; business metrics tell you the system is wrong. You need both.
- **Measuring `/health` and `/metrics` endpoints**: These are noise — exclude them.

---

## Replicate This Checklist

- [ ] Create `metrics.py` that defines all metrics (don't scatter them across files)
- [ ] Namespace by layer: `langgraph_`, `bedrock_`, `postgres_`, `mcp_`, `s3_`, `qdrant_`
- [ ] Set custom histogram buckets matching the expected distribution (not defaults)
- [ ] Use `prometheus-fastapi-instrumentator` for HTTP layer; exclude `/health` and `/metrics`
- [ ] Add `active_conversations` Gauge with `inc()` at request start, `dec()` in `finally`
- [ ] Track token usage: `input`, `output`, `cache_read`, `cache_write` separately
- [ ] Add business KPI counters: queries by customer, by entity type, retrieval hit rate
- [ ] Create `MetricsUpdater` background task for pool stats and external service sizes
- [ ] Keep high-cardinality labels (customer_id, shipment_id) only on Counters, not Histograms
- [ ] Expose `/metrics` endpoint via `Instrumentator.expose(app, endpoint="/metrics")`
