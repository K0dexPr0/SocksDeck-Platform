# Stage 1R — installer resource preflight

## Purpose

Check CPU, available memory and free disk before any installation or service mutation. This stage is read-only and does not reserve resources.

## Linux role thresholds

| Role | Available memory | CPU | Free space on root | 
|---|---:|---:|---:|
| Control plane | 2,048 MiB | 2 logical CPUs | 10,240 MiB |
| Agent | 512 MiB | 1 logical CPU | 2,048 MiB |

Run `sh deploy/installer/linux/check-resources.sh agent` or `sh deploy/installer/linux/check-resources.sh control-plane`.

Thresholds are conservative minimum preflight gates, not sizing recommendations or proof of production capacity. The control plane may need substantially more resources depending on tenants, nodes, telemetry retention, database load and proxy engines. A small 1-GiB VPS should not pass the control-plane gate.

## Windows agent

Run `powershell -File deploy/installer/windows/Test-ResourceRequirements.ps1 -Role Agent`. Windows currently has an agent-only resource profile. Windows control-plane installation is not declared supported by this stage.

## Safety and limitations

- No package installation, download, service registration, firewall or configuration changes.
- Inventory failures fail closed; the installer must not guess resource availability.
- Disk check currently measures the root/system volume only. Future install plans must check each target filesystem separately.
- These checks do not validate database capacity, network reachability, TLS, ports, IOPS, CPU contention or workload throughput.
- A passed preflight is necessary but not sufficient for production deployment.
