# Database Best Practices

Data layer decisions are hard to reverse once in production — get schema, query, and
transaction discipline right early.

---

## Normalize First, Denormalize Deliberately

- Start normalized (3NF) so each fact lives in one place — avoids update anomalies.
- Denormalize only when profiling shows a specific read pattern is too slow
  (e.g., a hot dashboard query joining 6 tables per request).
- Document *why* a denormalized column exists (e.g., `orders.customer_name_snapshot`)
  so the next engineer doesn't "fix" it into a join.

---

## Indexing

- Index columns used in `WHERE`, `JOIN`, and `ORDER BY` — not every column.
- Composite indexes: order columns by selectivity (most selective first) and match
  the query's filter order.
- Watch for indexes that silently rot: unused indexes still cost writes. Audit with
  `pg_stat_user_indexes` (Postgres) or equivalent periodically.

```sql
-- Composite index supporting "find recent orders for a customer"
CREATE INDEX idx_orders_customer_created
    ON orders (customer_id, created_at DESC);
```

---

## Foreign Keys and Referential Integrity

- Enforce relationships with real foreign keys, not just application-level checks —
  the database is the last line of defense against orphaned rows.
- Use `ON DELETE RESTRICT` by default; only use `CASCADE` when the child truly has
  no meaning without the parent.

---

## Transactions

- Wrap multi-statement writes that must succeed or fail together in a single
  transaction — never leave the database in a partially-updated state.
- Keep transactions short: no network calls, no waiting on user input, inside an
  open transaction — long transactions hold locks and block other writers.
- Pick the isolation level deliberately (`READ COMMITTED` is the sane default for
  most OLTP workloads); reach for `SERIALIZABLE` only for invariants that truly
  need it, since it costs throughput.

```python
async with session.begin():
    order = await order_repo.create(session, cmd)
    await ledger_repo.debit(session, cmd.user_id, cmd.amount)
    # both succeed or both roll back
```

---

## Avoid N+1 Queries

- Batch-load related rows instead of querying per-item in a loop — use `JOIN`,
  `IN (...)`, or an ORM's eager-loading (`selectinload`, `joinedload` in SQLAlchemy).
- Treat "N+1 in a hot path" as a bug, not a style nit — it's the most common
  production latency cause in data-backed services.

```python
# Bad — one query per order (N+1)
orders = await order_repo.list_for_customer(customer_id)
for order in orders:
    order.lines = await line_repo.list_for_order(order.id)

# Good — one query for orders, one batched query for all their lines
orders = await order_repo.list_for_customer(customer_id)
lines_by_order = await line_repo.list_for_orders([o.id for o in orders])
```

---

## Parameterized Queries — Never String-Build SQL

- Always use parameter binding (`%s`, `:name`, or the ORM's query builder) —
  never f-string or `.format()` a value into SQL. This is the #1 SQL injection vector.

```python
# Never
cursor.execute(f"SELECT * FROM users WHERE email = '{email}'")

# Always
cursor.execute("SELECT * FROM users WHERE email = %s", (email,))
```

---

## Avoid `SELECT *`

- Name the columns you need. `SELECT *` breaks when columns are added/reordered,
  pulls unnecessary data over the wire, and defeats covering indexes.

```sql
-- Never
SELECT * FROM orders WHERE customer_id = 42;

-- Always
SELECT id, status, total_amount, created_at
FROM orders
WHERE customer_id = 42;
```

---

## Connection Pooling

- Never open a raw connection per request — use a pool (`asyncpg` pool, SQLAlchemy
  `QueuePool`, `pgbouncer` in front of Postgres) sized to your workload, not to
  "as many as possible."
- Set sane pool timeouts so a starved pool fails fast with a clear error instead of
  hanging the whole service.
