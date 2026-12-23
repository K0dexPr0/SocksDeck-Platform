# Stage 2B — Restricted privileged host service executor

## Threat model

The web API is a network-facing, unprivileged process. It must not gain a general root shell merely because the product manages a VPS. This implementation keeps privilege in a separate root-owned systemd socket-activated helper.

## Request channel

- Unix stream socket: `/run/socksdeck-hostctl.sock`
- Owner/group/mode: `root:socksdeck-api 0660`
- API service remains `NoNewPrivileges=true`.
- Per-connection executor runs as root from a root-owned, non-writable executable.
- Socket activation limits concurrency to 16 instances.
- Request size is bounded to 4 KiB; response size is bounded by the API client.

## Allowlist and operations

The helper reads `/etc/socksdeck/managed-services.allowlist`, owned by root and not writable by the API account. It accepts only four operation verbs: `status`, `start`, `stop`, and `restart`.

Unit names must match a strict service-unit character pattern and must exactly match an allowlist entry. The helper calls the fixed `/usr/bin/systemctl` binary using a subprocess argument array. It never invokes a shell, evaluates a command string, or accepts arbitrary command arguments.

The initial list excludes SSH, network managers, firewall services, PostgreSQL, Caddy and SocksDeck itself. Administrators may edit the allowlist as root; the API cannot.

## Authentication, authorization and CSRF

The API exposes host service inventory under the dedicated `socksdeck:platform:host.services.read` claim and mutating controls under `socksdeck:platform:host.services.manage`. The standalone first owner receives these platform claims. Cloud/OIDC identities must be explicitly granted equivalent claims by the trusted identity provider.

Local cookie-session mutations require the antiforgery header. Host operations are rate-limited. Stop and restart require a reason plus the exact confirmation phrase `CONFIRM`.

## Audit integrity

Migration 011 creates an append-only audit table. The API runtime role receives SELECT and INSERT only; UPDATE, DELETE and TRUNCATE are revoked. The API writes a durable `requested` event before invoking the privileged executor, then appends a `succeeded` or `failed` result. If the result append fails after an operation, the request event remains as evidence that execution was attempted.

## Failure behavior

- Missing socket/allowlist: return 503; no fallback to direct systemctl or shell.
- Invalid operation/unit: reject before privileged execution.
- Executor timeout or transport failure: fail closed and return an error.
- Unlisted service: helper rejects even if the API route is called directly.
- Core services remain excluded by default.

This executor is not an arbitrary remote command channel and must not be extended to accept free-form command lines.
