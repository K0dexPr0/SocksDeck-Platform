# Stage 2A — Local authentication service

## Implemented in this slice

- ASP.NET Core Identity `PasswordHasher` is used for password hashing and verification; no custom password cryptography is introduced.
- Initial owner bootstrap normalizes and validates email, enforces a minimum 12-character password, hashes the password in the API, and calls the restricted database bootstrap function.
- Login resolves the local account through its stored issuer/subject identity and verifies the encoded password hash.
- Unknown accounts perform a dummy hash verification and return the same failure result as invalid credentials.
- Failed attempts are serialized by locking the account row. Five consecutive failures trigger a 15-minute lockout.
- Successful login resets lockout counters, updates last-login time, and transparently upgrades outdated password hashes.
- Session validation checks the installation issuer, account subject, current security stamp and enabled state through a narrow SECURITY DEFINER function.
- Runtime SQL access is column-scoped: the API can read only account identifiers and lockout counters directly; it cannot directly SELECT password hashes or the global identity map.
- Session cookies slide within an eight-hour idle expiry but are rejected after a 24-hour absolute lifetime.
- Session revocation rotates the security stamp, invalidating sessions that carry the old value.

## Security boundaries

- The API does not accept tenant IDs, roles, issuer values, or subjects from the login request.
- The database bootstrap function creates the tenant, local identity, owner membership, and account atomically.
- The local authentication service returns the exact issuer/subject pair from the database for the existing tenant membership resolver.
- Authentication endpoints and browser cookie sessions are not exposed by this service-only slice; those are implemented separately before standalone login is considered usable.

## Validation

- Unit coverage exercises email normalization, password bounds, control-character rejection, tenant slug syntax, and display-name validation.
- PostgreSQL integration coverage from the preceding slice exercises concurrent first-owner bootstrap.
- CI and runtime integration must pass before merge; no successful build or test result is claimed by this document.
