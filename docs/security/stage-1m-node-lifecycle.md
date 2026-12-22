# Stage 1M — tenant-scoped node lifecycle and revocation

## Endpoints

All endpoints require a validated OIDC identity, an active membership in the selected tenant (X-SocksDeck-Tenant header) and the database-backed Manage policy. Only tenant owner and admin roles are authorized.

- POST /api/v1/tenant/nodes/{nodeId}/disable
- POST /api/v1/tenant/nodes/{nodeId}/enable
- POST /api/v1/tenant/nodes/{nodeId}/revoke

Each request requires a JSON reason containing 1–500 printable characters. Do not put passwords, tokens, private keys or other secrets in the reason.

## Allowed transitions

| Action | Allowed prior states | Result |
|---|---|---|
| Disable | pending, online, offline | disabled |
| Enable | disabled | offline |
| Revoke | pending, online, offline, disabled | revoked |

Revocation is terminal. A revoked node cannot be enabled again; it must be enrolled as a separate node with a distinct name and a new enrollment token and key. Enabling a disabled node moves it to offline; a fresh signed heartbeat is required to return it to online.

## Transaction and isolation guarantees

- The node is selected and locked with SELECT FOR UPDATE inside the current tenant session.
- PostgreSQL RLS scopes the operation to the authenticated tenant; the API accepts no tenant ID for the target node.
- The state change and append-only tenant audit event share the same transaction. The endpoint commits only after both succeed.
- Audit records include actor identity, action, resource ID, previous/new state and the supplied reason.
- Cross-tenant node IDs resolve as not found. No node DELETE operation exists.
- Disabled and revoked nodes are already excluded from the signed-heartbeat identity resolver, so they cannot reconnect or update last-seen state.

## Security boundary

These endpoints manage node registration state only. They do not execute commands, alter firewall rules, install software, change proxy listeners, or stop/start operating-system services. Service execution remains disabled pending a separate approval/backup/rollback/health-check orchestration stage.
