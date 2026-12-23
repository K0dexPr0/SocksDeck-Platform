# Stage 1R — installer resource preflight

## Profiles

| Profile | Total RAM | Available RAM before install | CPU | Free root filesystem |
|---|---:|---:|---:|---:|
| Control plane Lite | 480 MiB | 256 MiB | 1 logical CPU | 7,168 MiB |
| Control plane Full | 2,048 MiB | 2,048 MiB | 2 logical CPUs | 10,240 MiB |
| Agent | 512 MiB | 512 MiB | 1 logical CPU | 2,048 MiB |

Run `sh deploy/installer/linux/check-resources.sh control-plane-lite`, `control-plane-full`, or `agent`.

Lite is designed for a nominal 512 MB VPS / 10 GB disk and deliberately excludes Xray and sing-box at installation time. It retains the local ADM, PostgreSQL, Caddy, 3proxy SOCKS5 and HTTP CONNECT. These thresholds are preflight floors, not proof of workload capacity or production certification. The Lite profile is intended for one VPS and a small number of low-throughput proxy accounts.

Full retains the optional protocol engines and uses the previous conservative resource floor.

## Safety and limitations

- No package installation, download, service registration, firewall or configuration changes.
- Inventory failures fail closed; the installer must not guess resource availability.
- Disk check measures free space on the root filesystem; future layouts must check every target filesystem separately.
- A passed preflight is necessary but not sufficient: actual peak memory, storage growth, IOPS, throughput, database load and proxy concurrency still require measurement on a real VPS.
- Lite does not automatically create swap or change the provider's disk/partition layout.
