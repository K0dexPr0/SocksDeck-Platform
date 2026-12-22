# Stage 1U — cross-platform agent installation and release packaging

## Scope

This stage adds explicit install/uninstall workflows for the SocksDeck node agent on Linux/systemd and Windows Service Control Manager hosts. Installation is intentionally separate from enrollment and service startup.

## Linux

Publish the agent for `linux-x64` or `linux-arm64`, extract its release bundle, then run:

```sh
sudo bash ./deploy/installer/linux/install-agent.sh --payload .
sudo -u socksdeck-agent /opt/socksdeck-agent/SocksDeck.Agent enroll https://panel.example.com node-name
sudo systemctl start socksdeck-agent.service
```

The installer refuses to overwrite an existing service or binary, creates a dedicated non-login account, installs a hardened systemd unit and enables it without starting it. Enrollment runs as the service account so the key/state files are created with the correct owner and 0700/0600 permissions.

Uninstall removes the service and binaries but preserves enrollment data by default. Pass `--purge` only when intentionally destroying the node identity.

## Windows

Run elevated PowerShell with a published `win-x64` or `win-arm64` bundle:

```powershell
.\deploy\installer\windows\Install-Agent.ps1 -PayloadDirectory .
& "$env:ProgramFiles\SocksDeck\Agent\SocksDeck.Agent.exe" enroll https://panel.example.com node-name
Start-Service SocksDeckAgent
```

The Windows service runs as LocalService, matching the agent key store's protected ACL. Enrollment is separate; the service is created in Manual start mode and is not started until enrollment completes.

Uninstall preserves `%ProgramData%\SocksDeck\Agent` by default. Use `-Purge` only when intentionally destroying the node identity. The installer and uninstaller are included under `deploy/installer/windows/` in the extracted bundle.

## Safety and current limitations

- No remote shell or arbitrary command execution is installed by this stage.
- The agent currently enrolls and sends signed heartbeats; remote operational commands are not yet implemented.
- Installers do not modify firewall rules, DNS, proxy listeners or unrelated services.
- Existing service identities and install directories cause a hard stop; upgrades require a separate backup/verification workflow.
- Linux installation requires systemd and does not claim support for non-systemd init systems.
- Release artifacts must be checksum-verified before use. CI packaging produces platform-specific bundles; signature verification is a separate release-signing gate.
- The control-plane API/dashboard deployment is a separate stage and still requires PostgreSQL with full TLS verification and an OIDC identity provider.
