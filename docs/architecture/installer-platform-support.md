# Installer compatibility policy

## Product requirement

The SocksDeck installer is not Ubuntu 24.04-only. Ubuntu Server 24.04 LTS is the first integration-test target, not a hard-coded product restriction.

## Detection before mutation

The installer must detect and validate:
- Linux distribution and release from /etc/os-release.
- CPU architecture and userspace architecture.
- Init/service manager and systemd availability.
- Package manager and required package versions.
- Disk, memory and CPU resources.
- Required ports, existing services, firewall manager and privilege model.

Unknown or unsupported platforms must stop safely. The installer must never guess a package manager or overwrite an unrelated service.

## Initial compatibility tiers

| Tier | Platform family | Policy |
|---|---|---|
| Primary validation | Ubuntu Server 24.04 LTS x86_64 | First end-to-end installer and upgrade tests |
| Planned supported | Ubuntu Server 22.04 LTS x86_64 | Add after package and systemd integration tests |
| Planned supported | Debian 12 x86_64 | Add after package and systemd integration tests |
| Candidate | Debian 13 x86_64 | Validate runtime and package availability before support declaration |
| Candidate | Rocky Linux 9 / AlmaLinux 9 x86_64 | Validate SELinux, firewalld, package and systemd integration |
| Candidate | Other systemd Linux distributions | Require an explicit compatibility profile and CI coverage |

These are target tiers, not a claim that installers already exist or every release is supported.

## Architecture and service model

- x86_64 is the initial validated architecture; ARM64 is a planned compatibility target.
- systemd is the initial service manager. Non-systemd systems need a separate service adapter.
- Distribution-specific package adapters must sit behind a common installer interface.
- Use a pinned, verified .NET runtime deployment strategy; do not assume an SDK is preinstalled.
- Caddy and PostgreSQL installation/configuration must be explicit, version-pinned and reversible.
- Do not modify nameservers, unrelated firewall rules, or existing services.
- Install, upgrade, uninstall, backup, restore and rollback must be idempotent and tested on disposable VMs.

## Release gate

A distribution/architecture is declared supported only after clean install, upgrade, restart, uninstall, backup/restore, rollback, permissions, firewall-diff and health-check tests pass on a clean VM. The installer must report support status before mutation and provide a dry-run plan.
