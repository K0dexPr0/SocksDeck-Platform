# Stage 2B — Host service administration

## Available controls

The standalone VPS panel can inventory and manage only the services listed in the root-owned allowlist at:

`/etc/socksdeck/managed-services.allowlist`

Candidates include Nginx, Apache, Docker, containerd, Fail2ban, Redis, PostgreSQL, Caddy and the SocksDeck proxy engine units. The standalone installer materializes only candidates that systemd reports as loaded; units absent from the VPS are omitted from the panel.

The UI supports:

- Read current systemd unit state.
- Start an allowlisted service.
- Stop an allowlisted service.
- Restart an allowlisted service.

Stop and restart require both a reason and typing `CONFIRM`. All mutating requests are authenticated, CSRF-protected for local cookie sessions, rate-limited, and audited before execution. The audit result is appended after execution.

## Privileged execution boundary

The API process remains the unprivileged `socksdeck-api` account with `NoNewPrivileges=true`. It does not receive sudo access or arbitrary shell execution.

A systemd socket at `/run/socksdeck-hostctl.sock` grants that account access to a root-owned per-request executor. The executor:

1. Accepts one bounded JSON request.
2. Validates the operation against `status/start/stop/restart`.
3. Validates the unit name and checks the root-owned allowlist.
4. Calls the fixed `/usr/bin/systemctl` executable with an argument array and no shell.
5. Returns bounded structured state and writes operational messages to its systemd journal.

The executor is sandboxed by systemd and runs once per accepted socket connection. The API cannot change the allowlist. Only a root administrator can edit it.

## Excluded services

The initial allowlist intentionally excludes SSH, networking, firewall, PostgreSQL, Caddy and the SocksDeck API. Stopping those services could sever access, interrupt the control plane or disable its database. These services are not controllable from the panel.

No arbitrary systemctl unit names, package commands, shell strings, firewall commands, DNS edits or filesystem writes are accepted.

## Audit

Migration 011 creates an append-only `socksdeck_host_service_audit` table. The runtime role can SELECT and INSERT but cannot UPDATE or DELETE. Each operation records actor issuer/subject, operation, unit, reason, outcome and a bounded detail code. The panel displays recent events.

## Installation

The standalone installer applies migration 011, installs the root-owned helper and allowlist, installs the systemd socket and template service, then enables the socket. The installer preserves an existing administrator-edited allowlist and repairs its ownership/mode to root:root 0644.

## Current boundary

This is the first host-management slice. It does not yet provide firewall administration, DNS management, package management, process killing, arbitrary command execution, kernel tuning or full resource controls. Those require separate typed operations and additional safety gates.


## Standalone installer allowlist

The standalone installer treats the checked-in service allowlist as a candidate list. After installing the VPS stack and reloading systemd, it writes only candidate `.service` units whose `LoadState` is `loaded` on that operating system. Required SocksDeck, Caddy and PostgreSQL units must be present or installation fails. This avoids a status dashboard failing because an optional service such as Docker, Fail2ban, Nginx or SSH is not installed on a particular Debian/Ubuntu image.


The default candidate list deliberately excludes SSH/sshd, UFW/firewalld and systemd-resolved because stopping or restarting remote-access, firewall or DNS services can sever the administrator's connection. They require a deliberate, separately reviewed allowlist change.
