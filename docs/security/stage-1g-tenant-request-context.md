# Stage 1G — validated tenant membership and transaction context

## Purpose

Connect an already validated OIDC identity to SocksDeck tenant memberships. The tenant ID supplied by a future client is only a requested selection; the API verifies that the exact issuer/subject pair has an active membership before setting PostgreSQL row-level security context.

## Database migration

Apply migrations in order: 001, 002, 003, then 004.

Before migration 004, provision `socksdeck_identity_resolver` using `database/provisioning/001_create_roles.example.sql`.

The resolver role is intentionally:
- `NOLOGIN BYPASSRLS`.
- Never granted to `socksdeck_api`.
- Granted SELECT on tenant and membership tables, and SELECT+INSERT on the external identity map only.
- Owner of two narrowly scoped SECURITY DEFINER functions.
- Not granted UPDATE or DELETE on tenant/membership data.

Migration 004 temporarily grants CREATE on schema public to transfer ownership of the two functions, then revokes it. Run migrations with the privileged migration role (or a DBA identity with equivalent owner-transfer rights). The provisioning example grants the resolver role to `socksdeck_migrator`; never grant it to the API login.

Why BYPASSRLS is used: migrations 003 applies FORCE ROW LEVEL SECURITY, including to table owners. A SECURITY DEFINER function owned by an ordinary table owner would still see zero rows without tenant context. The separate no-login function owner bypasses RLS only for its tightly scoped SELECT/INSERT grants. The runtime role does not receive BYPASSRLS.

## API behavior

`TenantMembershipResolver.ListActiveAsync(issuer, subject)` calls the database function and returns only active memberships for the exact external identity.

`OpenTenantSessionAsync(issuer, subject, selectedTenantId)`:
1. Opens a dedicated connection and transaction.
2. Resolves memberships from validated issuer + subject.
3. Rejects a tenant ID not present in that membership result.
4. Sets `socksdeck.tenant_id` with `set_config(..., true)`, making the setting transaction-local.
5. Returns a session that owns the connection and transaction.

The caller must explicitly call `CommitAsync` for a successful write transaction. Disposing an uncommitted session rolls it back. The connection and transaction are disposed together; tenant context cannot leak to the next pooled connection user.

## Trust boundaries

- Pass only `iss` and `sub` from the principal after JwtBearer validation.
- Do not normalize issuer values; OIDC issuer matching is exact.
- Do not accept tenant role or membership status from request headers, query strings, or unvalidated token role claims.
- A requested tenant ID never grants access by itself.
- Tenant-scoped database commands must use the returned session's same connection and transaction. Opening a second connection loses the transaction-local RLS context.
- Do not add tenant endpoints until authentication middleware and endpoint authorization policies are wired and tested.

## Tests

PostgreSQL 16 integration tests verify:
- active membership enumeration is scoped to the exact issuer/subject pair;
- suspended memberships are excluded;
- unknown identities receive no memberships;
- a selected tenant is bound transaction-locally before a session is returned;
- an identity cannot select another tenant by guessing its UUID;
- disposing a session rolls back and closes the connection;
- existing RLS denies missing context and cross-tenant writes.

This stage does not add login UI, tenant-management endpoints, membership mutation, invitations, last-owner protections, public ingress, agent enrollment, VPS deployment, or service execution.
