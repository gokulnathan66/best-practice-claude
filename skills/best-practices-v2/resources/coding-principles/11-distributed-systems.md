# Distributed Systems Patterns

For cross-service workflows, DDD/clean architectures often pair with event-driven patterns.

---

## Event-Driven Architecture: Sagas and Outbox

### Saga Pattern

Orchestrates multi-step business workflows across services with compensating actions when a step fails.

Example:

1. Create order.
2. Reserve payment.
3. Provision resource.
4. If any step fails, trigger compensations (refund payment, cancel order).

---

### Transactional Outbox Pattern

Ensures DB changes and event publication stay consistent.

- Instead of publishing directly to Kafka/RabbitMQ in the same transaction, you:
  - Write domain data and an "outbox" event to the same DB transaction.
  - A background process polls the outbox table and publishes events to the bus; when successful, it marks them sent.

Python sketch:

```python
# in a repository adapter
def save_order_and_event(session, order, event) -> None:
    session.add(order)
    session.add(OutboxEvent.from_domain_event(event))
    session.commit()

# background worker
def outbox_publisher():
    while True:
        events = fetch_unsent_events(limit=100)
        for ev in events:
            publish_to_bus(ev.topic, ev.payload)
            mark_event_sent(ev.id)
        sleep(1)
```

This gives you *at-least-once* delivery; consumers must be idempotent, which connects back to idempotent API and handler design.

---

## Idempotent Handlers and Consumers

When you combine retries, outbox, and distributed queues, every consumer must be idempotent.

**Patterns:**

- Use natural keys or unique constraints to prevent duplicate rows.
- For "apply operation" events (e.g., credit balance), store a processed event ID in the target table; if you see the same event again, skip it.

Example:

```python
def handle_credit_balance(event_id: str, user_id: int, amount: Decimal) -> None:
    if has_already_processed(event_id):
        return
    apply_credit(user_id, amount)
    mark_processed(event_id)
```

---

## Where These Fit in Your Doc

Given everything you already have, add new sections such as:

- "Idempotency and Safe Retries" (in the API and distributed systems chapter).
- "Rate Limiting and Quotas" (in API design / reliability chapter).
- "Event-Driven Workflows: Sagas and Outbox" (in the scaling/evolution chapter).
- "Idempotent Consumers and Exactly-Once Semantics" (tying event handling back to DDD and clean architecture).
