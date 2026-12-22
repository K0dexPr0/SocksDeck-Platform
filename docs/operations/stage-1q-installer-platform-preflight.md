# Stage 1Q — installer platform preflight

## Purpose
Establish a read-only, fail-closed platform detection contract before adding package installation, service changes, firewall changes or deployment automation.

## Linux detection
Run `deploy/installer/linux/detect-platform.sh`.

Recognized validation candidates:
- Ubuntu 22.04 and 24.04
- Debian 12 and 13
- Rocky Linux 9
- AlmaLinux 9

Candidate architectures: `x86_64` and `aarch64`. Every result is marked `recognized_candidate_not_yet_e2e_validated` until the complete install/upgrade/restart/uninstall/rollback matrix passes.

## Windows detection
Run `deploy/installer/windows/Detect-Platform.ps1`. The detector distinguishes client and server editions and reports x64 candidates. Windows client builds older than Windows 10 22H2 and Windows Server releases older than Server 2022 are rejected. This is preflight only; it does not install or register a service.

## Safety boundary
This stage performs no package installation or upgrade; creates no users, groups, directories or service units; does not enable/start/restart/stop services; does not change firewall, SSH, DNS, TLS or proxy listeners; and does not modify the VPS or legacy BAT.

Next stages must add signed/versioned artifacts, explicit install plans, resource checks, backups, atomic deployment, health checks, rollback and uninstall semantics. Control-plane and agent installation remain separate operations. The product installer must not be Ubuntu-24.04-only.