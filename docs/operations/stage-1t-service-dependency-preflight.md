# Stage 1T — service and dependency preflight

## Purpose

Read-only inspection of the host prerequisites and existing SocksDeck agent service identity before installation. Linux and Windows implementations report platform, architecture, package/service-manager availability and whether the SocksDeck agent service identity already exists.

## Safety contract

- No package installation, service creation, enablement, start, stop or restart.
- No firewall, DNS, proxy, configuration or user-account changes.
- No automatic adoption, overwrite or removal of an existing service.
- Existing service presence is reported as a conflict signal for a later explicit upgrade/recovery workflow.
- Missing or ambiguous prerequisites must be resolved before installation; the preflight does not guess or install dependencies.

## Linux

Run `sh deploy/installer/linux/check-dependencies.sh`. It reads `/etc/os-release`, detects architecture, searches known package-manager executables, checks whether systemd is active, and reports whether `socksdeck-agent.service` is registered.

## Windows

Run `pwsh -File deploy/installer/windows/Test-Dependencies.ps1`. It reports Windows version/architecture, PowerShell version, .NET 10 runtime visibility when the dotnet CLI is present, and whether the `SocksDeckAgent` service exists.

## Limitations

- Detection is observational and may be affected by permissions, containers, PATH and host policy.
- A package-manager executable does not prove repository availability or package compatibility.
- A registered systemd unit or Windows service is not proof that its binary/configuration is healthy or owned by this installer.
- .NET runtime detection is informational; the final deployment mode (self-contained vs framework-dependent) must determine whether a runtime is mandatory.
- No distribution or Windows release is declared supported by this stage. Support requires clean install, upgrade, uninstall and rollback integration tests on disposable hosts.
