# Stage 2A — Local authentication bootstrap

## Scope of this slice

This change establishes the PostgreSQL security boundary for a standalone installation's first local owner. The companion local-authentication service and endpoint slices expose one-time bootstrap, login, secure cookie sessions, CSRF protection, session inspection, and logout. Password recovery and account administration remain later work.

## Identity contract

- Every installation receives a stable UUID in `socksdeck_local_auth_bootstrap`.
- The local identity issuer is `urn:socksdeck:local:<installation-id>`.
- The subject is the generated local account UUID.
- The resulting issuer/subject pair uses the existing external-identity and tenant-membership resolver, so local and OIDC identities share the same authorization and tenant-isolation path without conflating their issuers.
- Email is normalized before persistence and is unique within the installation.
- Passwords are hashed in the API using ASP.NET Core Identity's vetted `PasswordHasher`; the database stores only the encoded hash. Password crypto is not implemented in SQL.

## One-time owner bootstrap

Migration `010_stage_2a_local_auth_bootstrap.sql` creates:

- A single installation/bootstrap row with a stable installation ID.
- Local account storage with password hash, security stamp, lockout counters, and timestamps.
- A `SECURITY DEFINER` bootstrap function that locks the singleton row, creates the tenant, local identity, owner membership, and account in one transaction, then records completion.

Concurrent first-owner requests serialize on the singleton row. Exactly one can complete. Subsequent attempts fail with SQLSTATE `55000`; the function never promotes an existing member or silently creates a second owner.

## Database privilege boundary

`socksdeck_local_authenticator` is `NOLOGIN BYPASSRLS`, is granted to the migration role only, and owns only the bootstrap and scoped login-lookup functions.
- It receives only the table privileges needed to create the first tenant, identity, owner membership, account, and bootstrap marker.
- `socksdeck_runtime` can read/update local account records for authentication and can execute the one-time bootstrap function. It cannot directly insert identities, tenants, memberships, or change bootstrap completion state.
- The API login must never be granted the local-authenticator role.
- The function uses a fixed `search_path`, validates its inputs, and has PUBLIC execution revoked.

## Migration order

Apply migrations 001–009 first, then 010. Provision the `socksdeck_local_authenticator` role through `database/provisioning/001_create_roles.example.sql` before applying migration 010.

## Validation

The PostgreSQL integration suite applies migration 010, calls the bootstrap function as the API login, races two first-owner attempts, and verifies that exactly one owner, account, installation issuer, and completion marker are persisted.

The integration test has been added but has not yet been reported as passing by CI. The GitHub Actions runs on the current Stage 1W head have been failing before job steps start, without runner logs; this is an infrastructure validation blocker, not evidence of a passing test.
