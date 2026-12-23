# Stage 2A — Local authentication HTTP and standalone installer

## HTTP surface

When PostgreSQL persistence is configured, the API exposes:

- `GET /api/v1/local-auth/status`: reports whether the one-time owner bootstrap is still required.
- `GET /api/v1/local-auth/csrf`: issues an antiforgery request token and stores its paired cookie.
- `POST /api/v1/local-auth/bootstrap`: creates the first owner and tenant exactly once, then issues a local session cookie.
- `POST /api/v1/local-auth/login`: verifies a local password and issues a session cookie.
- `GET /api/v1/local-auth/session`: returns the authenticated local account summary.
- `POST /api/v1/local-auth/logout`: rotates the account security stamp, revokes all local sessions and clears the current cookie.

Bootstrap and login require same-origin JSON requests with an exact Origin match. Login is rate-limited per remote address and the account service applies a five-failure, 15-minute lockout. Invalid account and invalid password results are indistinguishable.

## Session security

- Cookie name uses the `__Host-` prefix, Path=/, no Domain, Secure, HttpOnly and SameSite=Strict.
- Cookie idle lifetime is eight hours; the original session timestamp imposes a 24-hour absolute lifetime.
- Mutating requests that carry a local session cookie require the antiforgery header.
- The API validates issuer, subject, account-enabled state and security stamp against PostgreSQL on each local cookie authentication.
- ASP.NET Core Data Protection keys are persisted in a service-owned directory by the standalone installer so sessions remain verifiable after an API restart.
- OIDC bearer authentication remains supported; a policy scheme selects bearer validation for Authorization: Bearer requests and local cookie validation otherwise.

## Standalone installer

The release bundle includes `install.sh` and the Linux standalone installer. The installer supports Debian 12/13 and Ubuntu 22.04/24.04 on x86_64 and ARM64 systemd hosts.

It provisions a local PostgreSQL database, distinct API/runtime/migration/authenticator roles, migrations 001–010, PostgreSQL loopback TLS with VerifyFull client validation, the API service, persistent Data Protection keys and Caddy HTTPS ingress. It refuses port conflicts and active pre-existing PostgreSQL services. It does not alter the firewall or terminate existing processes.

## Not yet complete

The standalone installer now provides the control-plane and local owner experience, but the full ADM feature set is still in development. It does not yet install or configure the proxy engines, and it does not yet expose privileged host service controls. Those are the next Stage 2B/2C development slices.

## Validation status

Unit, PostgreSQL integration, shell syntax, web-panel and release packaging checks have been added or extended. GitHub Actions currently terminates all jobs before the first step starts and returns no step logs; therefore this change is not being represented as build- or test-passing until runners execute the jobs.
