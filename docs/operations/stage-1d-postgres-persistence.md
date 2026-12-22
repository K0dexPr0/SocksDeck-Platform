# Stage 1D — PostgreSQL approval and audit persistence

## Implemented in this slice

- PostgreSQL approval persistence using a unique plan ID and conflict-safe insert.
- Atomic, single-statement approval consumption. The conditional UPDATE requires the expected binding hash, an unused approval and an unexpired approval; concurrent callers cannot both consume it.
- Approval lifetime capped at 15 minutes and restricted to allowlisted mutating service operations.
- PostgreSQL audit append in a read-committed transaction, serialized with a transaction-scoped advisory lock.
- Tamper-evident audit hash chain: each event hash includes the previous event hash and canonical serialized event payload.
- SQL schema with constraints and indexes.

## Important security boundary

A hash chain detects edits/deletions when independently verified, but a database owner can rewrite the chain. It is not immutable against a privileged database administrator. Production deployment must:
1. Create separate migration-owner and runtime roles.
2. Grant the runtime role only required SELECT/INSERT privileges; deny UPDATE/DELETE/TRUNCATE on audit.
3. Keep migration credentials out of the API process.
4. Export audit checkpoints to independently controlled remote/WORM storage.
5. Verify chain continuity during audit export and periodic integrity checks.
6. Use TLS-verified PostgreSQL connections and secret injection; never store connection secrets in source or logs.

## Not yet complete

- No Npgsql package/provider or connection-factory registration is included.
- No production authentication middleware or HTTP approval endpoints are included.
- No transaction orchestrator yet binds approval consumption, recovery backup, service action and health verification.
- No service execution is enabled.
- Integration tests against PostgreSQL and concurrency/restart/failover tests remain required before this adapter is production-ready.
