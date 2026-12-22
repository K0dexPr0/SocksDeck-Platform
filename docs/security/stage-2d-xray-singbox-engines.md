# Stage 2D — Xray and sing-box supply-chain controls

- Binary archives are pinned to explicit upstream versions.
- The installer verifies GitHub release asset SHA-256 digests before extraction.
- Only the executable and Xray geo asset files are installed; archive scripts are not executed.
- Xray and sing-box run under distinct non-login system users.
- Their configuration directories are root-owned and group-readable by only the corresponding service account.
- The systemd units use `NoNewPrivileges=true`, empty capability sets, private devices and temporary directories, protected system paths, restricted address families, and bounded file descriptors.
- `ConditionPathExists` prevents either service from starting before a validated configuration exists.
- The host service allowlist contains fixed SocksDeck unit names. No API operation accepts a shell command or arbitrary unit name.

The installer does not open firewall ports. Operators must explicitly configure provider and host firewalls when protocol configuration is implemented and enabled.

This is supply-chain and service-isolation groundwork, not a claim that VLESS, Shadowsocks, Hysteria2, TUIC, VMess, or Trojan client provisioning is already complete.
