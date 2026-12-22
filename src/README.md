# Source layout

- `SocksDeck.Cli`: initial read-only VPS CLI.
- Core services and engine adapters will be introduced in separate projects only when their contracts and tests are defined.

The Stage 1A CLI intentionally does not install software, execute shell commands, modify firewall rules, create listeners or change host configuration.
