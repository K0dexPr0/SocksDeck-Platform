# Stage 1H — tenant request middleware and database-backed RBAC

## Request pipeline

For deployments with both OIDC and PostgreSQL configured, the pipeline is:

1. ASP.NET Core routing selects the endpoint.
2. JwtBearer validates the token and creates the principal.
3. `TenantContextMiddleware` intercepts only `/api/v1/tenant` paths.
4. It requires authenticated `iss` and `sub` claims plus the `X-SocksDeck-Tenant` header.
5. The header must be a canonical GUID. It is only a selector; `TenantMembershipResolver` verifies active membership for the exact issuer/subject pair.
6. The middleware holds the resulting transaction-scoped database session and populates the request-scoped `TenantRequestContext`.
7. ASP.NET Core authorization evaluates DB-backed tenant role policies.
8. The endpoint runs. The middleware clears the request context and disposes the session; uncommitted work is rolled back.

The middleware is deliberately ordered after authentication and before authorization. This ensures role handlers never authorize from a client-supplied role or an unvalidated token role claim.

## Tenant policies

| Policy | Allowed database roles |
|---|---|
| `SocksDeckTenantRead` | owner, admin, operator, viewer |
| `SocksDeckTenantOperate` | owner, admin, operator |
| `SocksDeckTenantManage` | owner, admin |

The role is read from the active membership row resolved by PostgreSQL. Unknown roles and unresolved tenant context are denied. Owner/admin billing and ownership-transfer capabilities remain separate future permissions.

## Current endpoint

`GET /api/v1/tenant/context` returns the selected tenant ID, slug, display name and database-backed role. It requires the read policy and `X-SocksDeck-Tenant: <canonical-guid>`.

The endpoint is only mapped when both OIDC and PostgreSQL are configured. Otherwise it returns 503 with a non-secret configuration reason. `/health/ready` now checks the required operation, tenant, node-registry and tenant-audit tables, both resolver functions, SECURITY DEFINER ownership by the dedicated NOLOGIN BYPASSRLS role, and confirms the runtime role has not inherited BYPASSRLS, the API login is not a member of the resolver role, and resolver/runtime table privileges remain within the least-privilege boundary. A reachable database with incomplete or incorrectly provisioned schema remains not-ready.

## Error behavior

- 401: no authenticated principal or required validated identity claims.
- 400: missing or malformed tenant selector.
- 403: identity has no active membership in the selected tenant.
- 503: PostgreSQL unavailable while resolving tenant context.
- 403 from authorization: the membership role does not meet the endpoint's policy.

Responses contain stable error codes only; no SQL, connection string, issuer metadata or database exception details are returned.

## Safety boundary

- Do not trust tenant IDs as authorization; every selection is revalidated against the database.
- Do not trust token roles, client roles or client membership state.
- Tenant-scoped data access must use the same `TenantDatabaseSession.Connection` and `Transaction` populated by middleware so PostgreSQL transaction-local RLS applies.
- Any future mutation endpoint must explicitly commit its transaction only after all validations succeed.
- Platform-host permissions remain separate from tenant roles.
- No tenant creation/invitation/member mutation, billing, public ingress, VPS deployment, firewall/DNS changes, proxy listeners, agent enrollment or service execution is included.

## Validation

CI includes role-matrix tests and PostgreSQL-backed middleware tests for:
- middleware ordering before authorization;
- owner and viewer behavior across read/operate/manage policies;
- unauthenticated, missing-tenant and cross-tenant request rejection;
- request context cleanup;
- non-tenant routes bypassing tenant resolution.
