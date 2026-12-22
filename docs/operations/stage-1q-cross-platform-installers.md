# Stage 1Q — cross-platform agent installers

## Design

The installer is not tied to Ubuntu 24.04 and does not install OS packages. Linux uses systemd plus standard account/file utilities; Windows uses the Service Control Manager. The Linux installer detects /etc/os-release, distribution family and available package manager for diagnostics, but does not invoke apt, dnf, yum or zypper.

## Linux

### Installer requirements

- Linux x86_64.
- systemd/systemctl 239 or newer.
- /etc/os-release.
- useradd, groupadd, getent, install, cp, find, chmod, chown and awk.
- A self-contained linux-x64 publish bundle containing the SocksDeck.Agent executable.

The script accepts Debian/Ubuntu, RHEL-family, SUSE-family and other systemd distributions in generic compatibility mode. It does not assume a particular package manager. CI exercises the complete install/uninstall path on a GitHub-hosted Ubuntu runner; Debian, RHEL-family and SUSE-family releases remain candidates until each is added to the OS test matrix. ARM64 is not enabled by this installer yet.

### Install

    dotnet publish src/SocksDeck.Agent/SocksDeck.Agent.csproj -c Release -r linux-x64 --self-contained true -o ./publish/linux-x64
    sudo bash deploy/linux/install.sh --bundle ./publish/linux-x64

The installer creates the socksdeck-agent system account/group, a 0700 data directory, a root-owned binary directory and the systemd unit. It does not enroll, enable or start the service.

After installation:

    sudo -u socksdeck-agent /opt/socksdeck-agent/SocksDeck.Agent enroll https://YOUR-CONTROL-PLANE node-name
    sudo systemctl enable --now socksdeck-agent

The service runs as the dedicated unprivileged account. Its systemd unit has no Linux capabilities, a read-only system view and restricted address families.

### Uninstall

    sudo bash deploy/linux/uninstall.sh

By default, binaries and the service unit are removed while the local node identity and private key are preserved. To permanently remove local identity data:

    sudo bash deploy/linux/uninstall.sh --purge-data

The dedicated Linux service account/group are preserved even with --purge-data to avoid deleting a pre-existing OS identity. Revoke the node in the control panel separately before purging a permanently retired device.

## Windows

### Installer requirements

- Windows x64.
- PowerShell 5.1 or later, elevated as Administrator.
- A self-contained win-x64 publish bundle containing SocksDeck.Agent.exe.

### Install

    dotnet publish src/SocksDeck.Agent/SocksDeck.Agent.csproj -c Release -r win-x64 --self-contained true -o ./publish/win-x64
    .\deploy\windows\install.ps1 -BundlePath .\publish\win-x64

The installer creates the Windows service under NT AUTHORITY\LocalService, protects the ProgramData agent directory with a restricted ACL, and sets the service to Manual. It does not enroll or start the service.

After installation, from an elevated PowerShell window:

    & "$env:ProgramFiles\SocksDeck\Agent\SocksDeck.Agent.exe" enroll https://YOUR-CONTROL-PLANE node-name
    Set-Service -Name SocksDeckAgent -StartupType Automatic
    Start-Service -Name SocksDeckAgent

### Uninstall

    .\deploy\windows\uninstall.ps1

The default preserves the local node identity and private key. Add -PurgeData only when permanently removing the local identity. Revoke the node in the control panel separately.

## Safety and limitations

- Installers refuse to overwrite an existing installation; an explicit transactional upgrade workflow is a later stage.
- Installers do not open firewall ports, change DNS, configure proxy listeners or alter the existing SocksDeck BAT.
- Neither installer starts the agent before enrollment.
- Linux install rollback removes resources created by a failed first installation. Windows install cleanup removes the newly created service/binary/data resources on failure.
- The current installer artifacts are x64 only. ARM64 packaging and tests remain pending.
- CI validates the Linux installer on Ubuntu and the Windows installer on Windows. Other Linux families are detected generically but must pass their own installation matrix before being declared officially supported.
