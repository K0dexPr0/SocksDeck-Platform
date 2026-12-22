# Stage 1P — native service hosting

SocksDeck.Agent now uses the .NET Generic Host when started with the run command.

## Windows

- Registers the Windows Service lifetime when launched by the Service Control Manager.
- Service name: SocksDeck Agent.
- Intended service identity: NT AUTHORITY\LocalService, which has read access to the DPAPI-protected key and agent state.
- When run interactively, the normal console lifetime remains available.

## Linux

- Registers the systemd lifetime when launched under systemd.
- The service unit should use Type=notify so systemd receives readiness and shutdown notifications.
- Intended account: dedicated socksdeck-agent user/group.
- The agent requires read access to /var/lib/socksdeck-agent and no write access after enrollment.

## Restart behavior

The agent handles transient HTTP/network failures internally with bounded backoff. It exits on disabled/revoked identity (HTTP 401/403) and on non-retryable client errors. The example unit uses Restart=on-failure with SuccessExitStatus=2 3: authentication rejection and other non-retryable client responses are controlled stops, while unexpected runtime failures can be restarted. Windows automatic recovery policy must likewise avoid repeatedly restarting on a normal service stop.

## Current boundary

This stage adds service-aware hosting and a hardened systemd unit example only. It does not yet install, upgrade, start or remove a Windows service or systemd unit. Cross-distribution installation scripts, OS detection, binary packaging, service ACLs and rollback are a separate installer stage. Ubuntu 24.04 is not the intended product limit; the installer design must detect the OS family, architecture, init system and package tooling, and declare support only after the relevant installation matrix passes.

No VPS, firewall, DNS, public ingress or proxy service changes are performed.
