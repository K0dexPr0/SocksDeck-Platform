# Stage 1E — Identity and tenant-isolation foundation

## Scope of this slice

This stage adds PostgreSQL primitives for external identity mapping, tenant records, tenant memberships and row-level tenant isolation. It does not add login screens, password storage, invitations, tenant administration endpoints or proxy-management endpoints.

## Identity model

- An external identity is keyed by the exact OpenID Connect issuer and subject pair. Email is not an identity key because it can change or be reassigned.
- The API must validate the OIDC/JWT signature, issuer, audience, expiry and allowed signing algorithms before resolving an identity.
- The API runtime role cannot directly read the global external-identity table. It receives execute permission on a narrowly scoped resolver function.
- The resolver is not an authentication mechanism; it must never be called with unvalidated claims.

## Tenant model

- A tenant is an independent customer/workspace with a stable UUID, unique lowercase slug and active/suspended state.
- Membership is explicit and unique per tenant/identity pair.
- Initial roles are owner, admin, operator and viewer. Fine-grained permission policies will be layered on top; roles are not a substitute for per-action authorization.
- Membership status is independently tracked.
- The API must derive the authenticated issuer and subject from a validated principal. A requested tenant selector is only a selection hint; the API must verify active membership before establishing tenant context.
- Never accept a trusted tenant ID, role or actor ID from request JSON or an unvalidated header.

## Database isolation

- Tenant and membership tables use PostgreSQL row-level security (RLS), including FORCE ROW LEVEL SECURITY.
- Every tenant-scoped database operation must run inside an explicit transaction after setting socksdeck.tenant_id with set_config(..., true) (transaction-local).
- A missing tenant context returns no tenant rows and cannot insert or mutate tenant rows.
- Transaction-local context prevents tenant state from leaking through pooled connections.
- The API runtime role receives no DELETE privilege in this foundation slice. Membership removal, invitations and last-owner protection require a later transactional application service.
- Global identity mapping is not tenant-scoped; it is intentionally inaccessible to direct runtime SELECT.

## Security invariants still required before endpoints

1. Validate OIDC tokens before identity resolution.
2. Resolve issuer/subject from the authenticated principal, never request fields.
3. Resolve requested tenant selection against active membership on every request or trusted server-side session.
4. Begin a DB transaction and set tenant context locally before any tenant-scoped query.
5. Enforce action-level authorization server-side, not merely role visibility in the UI.
6. Protect owner invariants: a tenant must never be left without an active owner.
7. Add cross-tenant read/write tests for every tenant-scoped resource table.
8. Ensure every pooled connection is returned with no session-level tenant setting.
9. Add audit events for membership, role and tenant lifecycle changes.

## Deliberately deferred

- OIDC provider selection and configuration.
- Browser login, secure cookie/session strategy, CSRF protection and logout.
- MFA, recovery, account linking and external identity lifecycle.
- Tenant creation/invitation/membership endpoints.
- Resource tables for nodes, proxy services, credentials, devices and usage.
- Tenant-aware operation approval and audit workflows.
- Production deployment and public ingress.

No authentication or administrative HTTP endpoint is exposed by this migration. Service execution remains disabled.
