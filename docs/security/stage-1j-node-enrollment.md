# Stage 1J — secure node enrollment token issuance

## API

`POST /api/v1/tenant/nodes/enrollment-tokens`

Requires:
- a valid OIDC access token;
- active membership in the selected tenant;
- `X-SocksDeck-Tenant` selecting that tenant;
- the database-backed `SocksDeckTenantManage` policy (owner/admin only).

Request body:

```json
{
  "nodeName": "edge-03",
  "lifetimeMinutes": 15
}
```

Node names must start with an ASCII letter or digit and contain only ASCII letters, digits, dot, dash or underscore. Lifetime is bounded to 5–60 minutes (default 15).

The endpoint returns a 256-bit cryptographically random Base64URL token exactly once. It sets `Cache-Control: no-store` and `Pragma: no-cache`. The token must not be placed in a URL, logs, telemetry, audit metadata or support tickets.

## Persistence and one-time behavior

- The raw token is generated from 32 random bytes.
- PostgreSQL stores only SHA-256 of those 32 bytes in the existing 32-byte `token_hash` column.
- Migration 006 adds a partial unique index so only one unconsumed/unrevoked token can exist per tenant/node name.
- Expired unconsumed tokens for that name are marked revoked before a replacement is issued. A partial unique index and transaction-level checks prevent concurrent issuance from creating multiple active tokens for the same tenant/node name.
- Existing node names and active enrollment tokens produce HTTP 409.
- Token creation and audit insertion share the request's tenant-scoped transaction. The endpoint returns the secret only after the transaction commits.
- A failed audit write prevents the token issuance transaction from committing.

The future agent enrollment endpoint must Base64URL-decode the supplied token to the original 32 bytes and compare SHA-256 against the stored hash using a constant-time comparison. It must atomically mark the token consumed and create the node in the same transaction. Those steps are not implemented in this stage.

## Tenant audit

Migration 006 adds `socksdeck_tenant_audit` with RLS enabled and forced. Runtime may SELECT and INSERT but cannot UPDATE or DELETE. The issuance event records tenant, actor identity, enrollment ID, node name and expiry. It never records the raw token or token hash.

The audit table is append-only for the runtime role, not immutable against a database owner or superuser. Stronger tamper evidence and external/WORM checkpoints remain future hardening work.

## Validation

PostgreSQL integration tests verify:
- token is 32 random bytes encoded as Base64URL;
- expiry respects the bounded lifetime;
- persisted hash matches SHA-256 of decoded token bytes;
- audit records the actor/event but not the raw token;
- only one active token exists per tenant/node name;
- invalid node names are rejected;
- enrollment-token and audit rows remain tenant-isolated.

## Deferred

No agent enrollment/identity proof, heartbeat, command channel, config synchronization, node status transition, proxy engine or service execution is introduced here. No VPS, firewall, DNS, public ingress or legacy BAT changes.
