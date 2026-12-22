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

- Npgsql provider and connection-factory registration are implemented in the API. Persistence services register only when `SocksDeck:Database:ConnectionString` is supplied. The configured connection is rejected unless it uses `SSL Mode=VerifyFull`, which enforces certificate-chain and hostname verification in Npgsql 10.
- No production authentication middleware or HTTP approval endpoints are included.
- No transaction orchestrator yet binds approval consumption, recovery backup, service action and health verification.
- No service execution is enabled.
- PostgreSQL 16 integration tests cover migration, uniqueness, expiry, binding mismatch, atomic single-use concurrency and serialized audit-chain verification. Production restart/failover, certificate rotation and backup/restore drills remain required.

## API provider configuration

Set `SocksDeck__Database__ConnectionString` through the deployment secret provider or process environment. Do not put credentials in appsettings files, command-line arguments, source control or logs. Example shape (use actual values and a trusted CA file):

```text
Host=db.example.internal;Database=socksdeck;Username=socksdeck_api;Password=<injected-secret>;SSL Mode=VerifyFull;Root Certificate=/etc/socksdeck/postgres-ca.crt
```

When the key is absent, the API keeps its foundation endpoints available but reports `503 database_not_configured` from `/health/ready`. When configured, it registers the PostgreSQL approval and audit stores and readiness checks a live database connection. Invalid TLS settings fail startup rather than silently downgrading.

The application process receives only the `socksdeck_api` login, a member of the restricted `socksdeck_runtime` role. The migration owner is separate. Provision roles with `database/provisioning/001_create_roles.example.sql`, apply schema migration 001 as the migration owner, then apply `002_runtime_role_grants.sql`, followed by tenant migrations 003 and 004, then node registry migration 005, enrollment/audit migration 006, agent-key enrollment migration 007, signed-heartbeat migration 008, and node-telemetry migration 009. Migration 004 transfers the two narrow identity-resolution SECURITY DEFINER functions to `socksdeck_identity_resolver`, a dedicated `NOLOGIN BYPASSRLS` role with only the table privileges those functions need. Provision these roles first; neither may ever be granted to `socksdeck_api`. Migration 008 transfers its two signed-agent SECURITY DEFINER functions to `socksdeck_agent_authenticator`, a dedicated `NOLOGIN BYPASSRLS` role with only node heartbeat, telemetry and replay-nonce privileges. Migration 009 adds the bounded latest telemetry snapshot and a body-signature/replay-protected telemetry function owned by the same role. The migration owner must have the required role-membership/owner-transfer privileges. The API login must not own tables or sequences.
