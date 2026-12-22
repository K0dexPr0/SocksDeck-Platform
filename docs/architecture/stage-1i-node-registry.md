# Stage 1I — tenant-scoped node registry

## Purpose

Introduce the first real ADM resource: VPS/Windows nodes owned by a tenant. A node is not considered connected or healthy merely because its row exists; live status must come from a future authenticated agent heartbeat.

## Database migration

Apply migration 005 after migrations 001–004.

### `socksdeck_nodes`

- Tenant-scoped UUID identity.
- Unique node name within a tenant; different tenants may use the same name.
- Explicit platform (`linux` / `windows`) and architecture (`x64` / `arm64` / `unknown`).
- Agent version, lifecycle status, last-seen timestamp and creation/update timestamps.
- New rows start as `pending`.
- RLS is enabled and forced. Runtime reads/writes are limited by the transaction-local tenant context.

Statuses are `pending`, `online`, `offline`, `disabled`, and `revoked`. Only an authenticated agent lifecycle service may transition online/offline state in a later stage.

### `socksdeck_node_enrollment_tokens`

- Stores only a 32-byte SHA-256 token hash, never the raw token.
- Tenant-scoped, node-name-bound, expiring and single-use by design.
- Includes created/expiry/consumed timestamps and the issuing identity.
- RLS is enabled and forced; no DELETE grant is provided.

The schema is ready for a later enrollment service, but this stage does not issue or consume enrollment tokens.

## API

`GET /api/v1/tenant/nodes` returns the node inventory for the selected tenant. It requires:
- validated OIDC authentication;
- an active membership selected by `X-SocksDeck-Tenant`;
- the database-backed `SocksDeckTenantRead` policy;
- the same tenant-scoped database session used by middleware.

The store accepts a `TenantDatabaseSession`, not a tenant ID, so callers cannot choose a different RLS scope at query time.

## Explicitly deferred

- Enrollment token issuance/consumption and agent bootstrap.
- Agent public-key registration, authentication, heartbeat, command polling or configuration sync.
- Node creation/update/disable/revoke HTTP endpoints.
- Proxy services, protocols, listeners and user credentials.
- Shell/command execution, service execution, firewall changes, public listeners or VPS deployment.

A row in the node registry is inventory metadata only. It does not represent a working agent connection or an active proxy.
