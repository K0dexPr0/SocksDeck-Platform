# Stage 2A — Local authentication service

## Implemented in this slice

- ASP.NET Core Identity `PasswordHasher` is used for password hashing and verification; no custom password cryptography is introduced.
- Initial owner bootstrap normalizes and validates email, enforces a minimum 12-character password, hashes the password in the API, and calls the restricted database bootstrap function.
- Login resolves the local account through its stored issuer/subject identity and verifies the encoded password hash.
- Unknown accounts perform a dummy hash verification and return the same failure result as invalid credentials.
- Failed attempts are serialized by locking the account row. Five consecutive failures trigger a 15-minute lockout.
- Successful login resets lockout counters, updates last-login time, and transparently upgrades outdated password hashes.
- Session validation compares the account's current security stamp and enabled state.
- Session revocation rotates the security stamp, invalidating sessions that carry the old value.
- HTTP endpoints expose first-owner bootstrap status, CSRF token issuance, one-time owner creation, local login, current-session inspection, and logout.
- The browser panel supports first-run setup and local login while preserving the existing OIDC Authorization Code + PKCE path.
- Local sessions use an eight-hour HttpOnly, Secure, SameSite=Strict host-only cookie. Mutating cookie-authenticated requests require a same-origin Origin header and antiforgery request token.
- Login and bootstrap are rate-limited by source IP; account-level failed-login counters enforce a 15-minute lockout after five failures.

## Security boundaries

- The API does not accept tenant IDs, roles, issuer values, or subjects from the login request.
- The database bootstrap function creates the tenant, local identity, owner membership, and account atomically.
- The local authentication service returns the exact issuer/subject pair from the database for the existing tenant membership resolver.
- Local authentication is enabled only when PostgreSQL is configured. OIDC remains available for Cloud and uses the bearer-token path.
- Cookie sessions are validated against the account security stamp on every authenticated request; logout clears the current browser session.

## Validation

- Unit coverage exercises email normalization, password bounds, control-character rejection, tenant slug syntax, display-name validation, and password hashing/verification.
- Authentication registration tests assert cookie flags, session lifetime, and antiforgery settings.
- PostgreSQL integration coverage exercises concurrent first-owner bootstrap and verifies that the API can use the scoped login lookup without direct access to the global identity table.
- PostgreSQL integration coverage from the preceding slice exercises concurrent first-owner bootstrap.
- CI and runtime integration must pass before merge; no successful build or test result is claimed by this document.
