# Stage 2C — Local host service management

## Architecture

The web API does not run as root and does not execute shell commands. A separate Linux-only `SocksDeck.Hostd` process runs under systemd as root with a dedicated primary group. It exposes a small JSON protocol over a filesystem-permission-protected Unix domain socket at:

`/run/socksdeck-hostd/control.sock`

The socket is owned by root, group `socksdeck-hostd`, and mode 0660. The API service receives only supplementary membership in that group. Hostd is not exposed on TCP, and the API does not receive sudo privileges.

## Strict allowlist

Hostd invokes only the fixed `/usr/bin/systemctl` executable through argument-list APIs; no shell is used and no caller-supplied command line is accepted.

Read-only inventory is restricted to:

- `socksdeck-api.service`
- `socksdeck-agent.service`
- `caddy.service`
- `postgresql.service`
- `3proxy.service`
- `xray.service`
- `sing-box.service`

Lifecycle operations (`start`, `stop`, `restart`) are restricted to:

- `socksdeck-agent.service`
- `3proxy.service`
- `xray.service`
- `sing-box.service`

The control API, Caddy ingress, and PostgreSQL are deliberately status-only. Unknown unit names and operations are rejected by both the API and Hostd.

## Authorization and audit

The API exposes the service inventory through the tenant-scoped API. Reading requires an active tenant membership; mutations require the tenant manage policy (owner/admin). Every mutation requires a reason and appends an event to the existing tenant audit table inside the active tenant database transaction.

The API returns 503 if the local broker is absent or unavailable. It does not fall back to sudo, shell execution, or direct systemctl invocation.

## Installation

The standalone `install.sh` release bundle installs the Hostd binary and hardened systemd unit, creates the dedicated socket group, adds only the API service account to that group, starts Hostd, and verifies the Unix socket before starting the API.

## Limitations

This is the first host-service management slice. It does not manage package updates, arbitrary system services, firewall rules, DNS, users, kernel settings, files, or unrestricted shell commands. The 3proxy engine is now installed and managed through the separate typed proxy-configuration operation described in [Stage 2D](stage-2d-3proxy-engine.md). Xray-core and sing-box remain subsequent stages.
