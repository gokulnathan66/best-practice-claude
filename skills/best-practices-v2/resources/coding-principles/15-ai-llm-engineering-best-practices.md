# AI/LLM Engineering Best Practices

Production LLM systems (RAG, agents, tool-calling pipelines) need the same discipline
as any backend service, plus a layer specific to non-deterministic model behavior.
This is *additive* to the coding-principles baseline — apply alongside
`02-clean-architecture.md`, `06-configuration-logging-security.md`, and
`14-error-handling-and-resilience.md`.

---

## Prompt Versioning and Testing

- Treat prompts as code: version them (git, or a prompt registry like Langfuse),
  never edit a production prompt in place without a diff and review.
- Write regression tests against a fixed set of inputs/expected properties for each
  prompt — a prompt change should not silently break behavior it used to handle.

```python
PROMPT_VERSION = "order-summarizer-v3"

def test_order_summarizer_handles_empty_order():
    result = summarize_order(order=Order(lines=[]), prompt_version=PROMPT_VERSION)
    assert "no items" in result.lower()
```

---

## Structured Outputs and Schema Validation

- Force structured output (JSON mode, tool-calling, or a Pydantic-validated schema)
  instead of parsing free text with regex — free-text parsing breaks the moment the
  model rephrases.
- Validate every model response against the schema before it reaches business logic;
  treat a validation failure as a retryable error, not a crash.

```python
from pydantic import BaseModel

class OrderExtraction(BaseModel):
    customer_name: str
    items: list[str]
    total: float

response = llm.generate(prompt, response_schema=OrderExtraction)
extraction = OrderExtraction.model_validate_json(response)
```

---

## Guardrails

- Put input guardrails (PII detection, prompt-injection filtering, topic scoping)
  before the prompt reaches the model, and output guardrails (toxicity, PII leakage,
  schema/format checks) before the response reaches the user.
- Guardrails are a pipeline stage, not a suggestion baked into the prompt text —
  a model can be talked out of prompt instructions; a code-level check cannot.

---

## Retrieval Evaluation (RAG)

- Evaluate retrieval and generation separately: retrieval precision/recall (are the
  right chunks coming back?) is a different failure mode from generation quality
  (is the answer grounded in those chunks?).
- Maintain a golden dataset of query → expected-chunk-ids to catch retrieval
  regressions when you change chunking, embeddings, or the index.

---

## Prompt Caching and Token Budgeting

- Structure prompts so the stable prefix (system prompt, few-shot examples, tool
  definitions) comes first and the variable content (user input) comes last —
  this maximizes prompt-cache hits on providers that support prefix caching.
- Budget tokens explicitly per request (system + context + history + generation) and
  truncate/summarize the oldest conversation turns first, not the system prompt.

---

## Embedding Versioning

- Tag every vector in the index with the embedding model version that produced it —
  mixing embeddings from different model versions in one index silently degrades
  retrieval quality with no obvious error.
- Re-embed and re-index fully on model upgrade; never partially migrate an index.

---

## Context Management

- Keep the domain/business logic ignorant of prompt formatting — a
  `ConversationContext` builder/adapter assembles the final prompt from structured
  history, the same way a repository assembles a domain object from a DB row.
- Cap context window usage with a defined eviction policy (sliding window,
  summarization, or importance-based retention) rather than growing until the
  provider throws a context-length error.

---

## Hallucination Detection and Model Fallback

- For high-stakes outputs, add a groundedness check: does the claim in the response
  trace back to retrieved context or tool output? Flag or reject ungrounded claims
  instead of returning them as-is.
- Define a fallback chain across models/providers (e.g., primary model → secondary
  model → cached/canned response) for availability, and log which tier served each
  request so degraded quality is visible, not silent.

---

## Retry Policies and Streaming

- Retry only on transient provider errors (rate limits, 5xx, timeouts) — never
  retry blindly on a malformed/unsafe response; route that to guardrail handling
  instead (see `14-error-handling-and-resilience.md`).
- For streaming responses, design the consumer to handle partial/interrupted
  streams gracefully — a dropped connection mid-stream should not corrupt
  downstream state.

---

## Conversation Memory

- Separate short-term memory (current session's turn history) from long-term
  memory (persisted facts/preferences across sessions) — they have different
  storage, eviction, and privacy requirements.
- Apply the same PII handling rules as `06-configuration-logging-security.md` to
  anything written to long-term memory — it's user data at rest.

---

## Human-in-the-Loop for High-Risk Actions

- Any agent action with real-world side effects (sending money, deleting data,
  sending external communication) requires an explicit confirmation step — the
  model proposes, a human or a hard-coded policy check approves.
- Log the model's reasoning/plan alongside the action taken, so a bad outcome can
  be traced back to *why* the agent decided to act, not just *what* it did.
