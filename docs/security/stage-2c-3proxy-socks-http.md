# Stage 2C — 3proxy credential and configuration security

## Credential lifecycle

- API validates username/password bounds and tenant scope.
- Passwords are passed only to a dedicated root-owned local helper over a Unix-domain socket.
- The helper invokes the fixed `3proxy_crypt` executable with a random 128-bit salt and the BLAKE2b-crypt format (`CR:$3$`).
- The helper returns only the encoded hash. It does not log the password or request body.
- PostgreSQL stores only the encoded hash; API list responses never include it.
- The 3proxy process reads a root-owned configuration file containing only password hashes.
- The proxy process runs as a dedicated unprivileged account.

## Tenant isolation

`socksdeck_proxy_users` has forced row-level security using the transaction-local tenant ID. Runtime has column-level privileges for user metadata and credential writes, but no direct SELECT privilege on `password_hash`. A dedicated NOLOGIN BYPASSRLS role owns `socksdeck_proxy_auth_snapshot()`; the API can execute this function to build the shared multi-tenant 3proxy config, but cannot query the global table directly.

The snapshot returns only enabled, unexpired username/hash pairs. A background reconciler refreshes the live config every minute, so expirations are enforced without waiting for a user action.

## Root helper

The proxy helper is separate from the generic host-service helper. It is socket-activated, accepts bounded JSON requests, and permits only:

- `hash-password`: hash one password using the fixed 3proxy utility.
- `apply-config`: validate ports, usernames, and encoded hash format; atomically replace the fixed config files; start/restart only `socksdeck-3proxy.service`.

No request field can choose a file path, executable, systemd unit, shell command, or firewall operation. The helper rolls back the previous config if service activation fails. It uses no shell for child process execution. Its systemd sandbox grants only `CAP_CHOWN` so the helper can assign the generated config files to the dedicated proxy group; it receives no other Linux capabilities.

## Exposure and operational safeguards

- Proxy listeners bind IPv4 wildcard addresses on TCP 1080 and 3128.
- Installer preflight refuses occupied ports and does not modify firewall rules.
- Operators must explicitly allow the proxy ports in the VPS/provider firewall.
- The initial config contains a random disabled identity whose secret is discarded; no usable client credential is created during installation.
- Password rotation invalidates the old proxy password after the config reconciler applies the new hash.
- Disabling or expiring an account removes it from the active credential list.
- A config reconciliation failure is surfaced as pending; the API does not claim the new credential is active.

## Validation gates

- Python tests cover password helper invocation, hash format validation, malformed users, port validation, idempotent config application, and systemd sandbox properties.
- PostgreSQL integration tests cover tenant RLS, denial of direct hash reads, and global snapshot filtering.
- CI must pass before the stage is merged. No production VPS install has been performed as part of repository development.
