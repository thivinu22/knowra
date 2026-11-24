# Architecture Decision Records

Short notes on *why* Knowra is built the way it is. Add one entry per significant decision.

---

## ADR-001: Multi-tenancy — shared schema + `tenant_id` + Postgres RLS

**Date:** 2026-11-24 · **Status:** Accepted

**Context.** Knowra targets many small organisations (societies, small businesses, tuition classes), potentially hundreds of tenants, each with documents, chunks and chat history that must never leak between tenants.

**Options considered.**
- *Database per tenant:* strongest isolation, but N databases to migrate, back up and pay for.
- *Schema per tenant:* good isolation, but N schemas to migrate (one can fail halfway), tenant sign-up requires DDL, and pgvector indexes and connection pools multiply.
- *Shared schema + `tenant_id` + RLS:* one migration, sign-up is an `INSERT`, scales to thousands of tenants.

**Decision.** Shared schema. Every tenant-scoped table has a `tenant_id` column protected by a Row-Level Security policy. The API connects as a limited role (`knowra_app`, no superuser, no BYPASSRLS) and runs `SET LOCAL app.current_tenant = '<id>'` at the start of each transaction. Missing context returns no rows (fail closed).

**Consequences.**
- A forgotten `WHERE tenant_id = ?` in Java code cannot leak data; the database enforces it.
- `SET LOCAL` (not `SET`) is required, because pooled connections are reused across requests.
- `tenant_id` is duplicated on child tables (`chunks`, `messages`) so each policy is a simple column comparison with no joins, which keeps vector search fast. Composite foreign keys guarantee the duplicate always matches the parent.
- `users` is global (no RLS): one person can belong to several tenants, and login happens before any tenant is chosen.
- If a large customer later needs physical isolation, that tenant alone can move to a dedicated database.

**Open questions.**
- Accepting an invitation happens before the user has tenant context, so a lookup by `token_hash` is blocked by RLS. Solve it in Week 2 (e.g. a narrow `SECURITY DEFINER` function).
- Embedding dimension (`vector(1536)`) depends on the model chosen in Week 4.
