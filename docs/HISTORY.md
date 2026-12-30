# Changelog


## (unreleased)

### Other

* Chore(packages): add socksdeck-core version 5.9.11 for arm64 and amd64 architectures. [socksdeck-com]

* Chore(packages): add socksdeck-core version 5.9.9 for arm64 and amd64 architectures. [socksdeck-com]

* Chore(panel): keep the v12 Shadowsocks port and fix the NekoBox download. [socksdeck-com]

* Docs: README demo with the admin panel on a MacBook and the user page on an iPhone. [lymanjre]

  docs/readme-demo/make_demo.py builds docs/demo-<lang>.webp from two
  screenshots: the Admin V2 dashboard in a browser on a MacBook and the user
  page on an iPhone 6.1", with the SocksDeck Manager icon (docs/readme-demo/icon.svg)
  in the dock. Right-to-left languages get a mirrored layout. The README in
  all languages now uses this picture; docs/readme-demo/README.md explains how
  to refresh it for a new release.

* Docs: refresh README in all languages. [lymanjre]

  Rewrite the README (English and every translation) for the current
  release: new feature list, fixed download links and file names,
  up-to-date install requirements and protocols, new screenshots from
  socksdeck.com, a per-language tutorials banner linking to socksdeck.com,
  and a working YouTube badge.

* Merge branch 'dev' of github.com:socksdeck/SocksDeck-Manager into dev. [socksdeck-com]

* Merge pull request #5677 from SocksDeck-Official/feat/version-commit. [SocksDeck]

  feat(install): record the panel's commit and version from git

* Feat(install): record the panel's commit and version when installing it from git. [SocksDeck-Official]

  The dev channel installs the panel from a fresh clone, so the installed
  package has no .git and the admin UI could only show "DEV". Write the
  clone's commit and its version to socksdeckpanel/COMMIT before installing;
  the panel shows them as "DEV <version> · <short commit>". The version
  text comes from commit_version, split out of get_commit_version, so it
  is the same text the dev update check compares.

* Chore(panel): update the panel (passwords kept as salted hashes) [socksdeck-com]

* Chore(panel): update the panel (passkey sign-in, send messages from the inbox) [socksdeck-com]

* Chore(panel): update the panel (usage reports applied once, kept until answered) [socksdeck-com]

* Chore(panel): merge the panel's dev (config health, migrations _v201 and _v202) [socksdeck-com]

* Feat(warp): start WARP only after an admin accepts Cloudflare's terms. [socksdeck-com]

  warp_in_use (scripts/common/utils.sh) follows the panel's rule: WARP is on and warp_tos_accepted is true. Install,
  restart and status use it, and the WARP services (wireguard, usque, sing-box) disable themselves instead of
  registering a Cloudflare account until then.

* Ci(panel): remove the Ninja i18n workflow. [socksdeck-com]

* Fix(config-health): make the automatic config checks opt-in and lighter (#5672) [socksdeck-com]

  Panel: the scheduled config health check is off unless an admin turns it on; it no longer starts Xray's Auto balancer
  and retries only the configs that failed.


## v14.2.0 (2026-11-06)

### Fix

* Guide the user after the owner password reset. [devnullstdout]

  socksdeck-panel-cli reset-owner-password prints nothing (click discards the
  command's return value), so both 'socksdeck reset-password' and the menu's
  'Press r' flow looked broken: the password really was reset, but the
  terminal showed no confirmation, no next steps, and the menu bounced
  straight back over the output.

  - scripts/socksdeck: after the reset print one line of guidance plus the
    panel links, so the user can immediately sign in (empty password) and
    set a new password on the Admins page.
  - scripts/menu.sh: hold in the admin submenu after the reset
    (NEED_KEY=1) instead of instantly redrawing the main menu over the
    output, with the same one-line guidance.

### Other

* Feat(openvpn): add OpenVPN UDP and TCP (panel) [socksdeck-com]

* Merge branch 'dev' of github.com:socksdeck/SocksDeck-Manager into dev. [socksdeck-com]

* Merge pull request #5663 from devnullstdout/fix/reset-password-feedback. [SocksDeck]

  fix: guide the user after the owner password reset

* Feat(haproxy): enhance HAProxy management with reload functionality and certificate handling. [socksdeck-com]

* Feat(admins): filter the admins page by any permission. [socksdeck-com]

* Feat(admins): each admin counts its users' traffic with a reset period like users. [socksdeck-com]

* Fix(mieru): give SocksDeck <= 5.5.5 the server IP, it fails when it cannot resolve the name. [socksdeck-com]

* Fix(utils): enhance certificate validation to support IP SANs and improve hostname checks. [socksdeck-com]

* Chore(packages): add socksdeck-core version 5.5.5 for arm64 and amd64 architectures. [socksdeck-com]

* Chore(panel): users page and bulk actions fast with thousands of users, bulk create up to 10 000. [socksdeck-com]

* Fix(install): cli-progress 3.0.5 (no leftover progress window at full CPU, socksdeck/cli_progress#6) [socksdeck-com]

* Chore(panel): sublink fixes for xray 26.10 / socksdeck-core 5.3 / mihomo 1.19.32, no https redirect loop behind a CDN on :80. [socksdeck-com]

* Feat: update xray to 26.10.31, socksdeck-core to 5.3.0 and telemt to 3.5.16. [socksdeck-com]

  install.sh installs socksdeck-core before the panel renders the configs: they are made for the installed version (socksdeckcore_version), so an older binary crash-looped on the new config.

* Merge pull request #5656 from DrvpnTM/fix/docker-lock-fd-5655. [SocksDeck]

  fix(docker): do not pass the caller's open files to services (#5655)

* Fix(docker): do not pass the caller's open files to services (#5655) [DR VPN | فیلتر شکن قوی]

  The systemctl shim started services with fork + execve and kept every
  inherited descriptor, so each daemon kept the 0-install.lock that
  set_lock holds during the apply. The flock was never released: socksdeck
  apply and the panel's Apply Changes failed with "Another installation is
  running" until the container restarted. Close descriptors above stderr
  before the exec, as systemd does.

* Fix(install): update installation scripts for socksdeck-core and mariadb-server. [socksdeck-com]

  - Marked the FakeTLS Proxy task as deprecated in install.sh, indicating that socksdeck-core now serves it with its own server.
  - Added a check in mysql/install.sh to abort if mariadb-server installation fails.
  - Enhanced package installation in utils.sh to handle dpkg lock issues more gracefully.
  - Restart socksdeck-core service if the running binary is deleted after an update.

* Fix(haproxy): upgrade haproxy-awslc to >= 3.4.7 (#5576) [socksdeck-com]

  Require a minimum patch so installs leave the 3.4.5 mux_quic crash
  (RESET_STREAM / upstream #3505) instead of treating any 3.4.x as done.

* Fix(firewall): keep per-table chain defs when saving iptables (#5649) [socksdeck-com]

  Dedupe iptables-save lines within each table only so Docker's :DOCKER
  in filter and nat both survive restore on hosts that also run Docker.

* Fix(ci): build linux/arm64 docker images (#5429) [socksdeck-com]

  Remove the matrix exclude that always dropped arm64 (github.ref never
  equals "tag") and raise the job timeout for QEMU cross-builds.

* Fix(docker): make i.socksdeck.com/docker/{release,beta,dev} installable (#5134) [socksdeck-com]

  Add common/docker-installer.sh shim, map release→latest / pull :beta/:dev,
  and rewrite compose+env so stable installs use the ghcr image without a
  local Dockerfile and keep DB/Redis URIs in sync with passwords.

* Fix(docker): pull prebuilt image for stable install (#5134) [socksdeck-com]

  Compose no longer requires a local Dockerfile; the installer tags the
  ghcr image and keeps DB/Redis URIs in sync with randomized passwords.

* Merge branch 'dev' of github.com:socksdeck/SocksDeck-Manager into dev. [socksdeck-com]

* Merge pull request #5651 from devnullstdout/feat/external-database. [SocksDeck]

  feat: support an external MySQL/MariaDB and Redis server

* Feat: support an external MySQL/MariaDB and Redis server. [devnullstdout]

  The panel's database URI (SQLALCHEMY_DATABASE_URI) and Redis URI
  (REDIS_URI_MAIN) were already read from the environment / app.cfg, but:

  - services/panel/run.sh regenerated both URIs on every install/apply run,
    clobbering any hand-configured external server back to the local MariaDB;
  - scripts/install.sh always installed the local MariaDB and Redis services,
    so pointing the panel elsewhere still left a heavier local stack running.

  Now:

  - services/panel/run.sh resolves the URIs in three steps: env var >
    URI persisted with a SOCKSDECK_EXTERNAL_* marker in app.cfg > the built-in
    local MariaDB/Redis with the durable generated passwords. The markers are
    rewritten together with the URIs, and the marker without any URI is a
    loud error instead of a silent fallback to a database that was never
    installed.
  - scripts/install.sh skips the local MySQL/Redis install when an external
    server is configured (is_panel_db_external / is_panel_redis_external in
    scripts/common/utils.sh) and prints the reason.
  - docker.env documents the external URIs and a
    docker-compose.external-db.yml drops the forced depends_on on the built-in
    containers for those who deploy with them.
  - docs/EXTERNAL_DATABASE.md covers the remote user provisioning, both
    install modes, the persistence behavior and how to go back to local.

* Enhance WARP service integration by introducing 'masque' support. Update scripts to manage 'socksdeck-warp' and 'wg-quick@warp' services, add new utility functions, and implement configuration handling for 'usque'. Include installation, status, and management scripts for 'usque' service. [socksdeck-com]

* Merge pull request #5644 from allanchan339/fix/panel-link-cert-check. [SocksDeck]

  fix(links): verify panel link certificates with openssl, not curl

* Fix(links): verify panel link certificates with openssl, not curl. [Allan Chan]

  curl loads the whole CA bundle before sending the TLS ClientHello. On slow
  boards that takes longer than the 100ms rpxy-l4 waits for the SNI of a new
  connection, so the probe is dropped and every valid certificate is reported
  as self-signed in the 'Open your panel' summary.

  openssl s_client sends the ClientHello immediately and still verifies the
  chain and hostname, so the trusted/self-signed split is correct again.

* Update rpxy-l4 to version 0.2.5 and modify add_version.sh to accept version as an argument. [socksdeck-com]

* Refactor reload.sh to improve service management: start socksdeck-telegram-proxy.service if inactive, and reload instead of try-reload-or-restart for user changes. [socksdeck-com]

* Update socksdeck-ss-faketls.service.j2 to use decoy_domain for failover configuration. [socksdeck-com]

* Enhance apply_users script to support users-only option and update related documentation. Modify reload.sh to prevent service restart when only user changes are applied. [socksdeck-com]

* Add socksdeck-dev skill documentation. [socksdeck-com]


## v14.0.5 (2026-10-20)

### Other

* Update subproject commit reference to c7684e1. [socksdeck-com]


## v14.0.4 (2026-10-20)

### Other

* Add journald and logrotate configuration to manage log sizes. [socksdeck-com]

  - Introduced journald.conf to limit journal log size to 500M and individual file size to 100M.
  - Added logrotate.conf to rotate logs exceeding 100M, ensuring they do not fill the disk.
  - Updated run.sh.j2 to copy these configurations and set up a cron job for log rotation.


## v14.0.3 (2026-10-20)

### Other

* Merge branch 'dev' of github.com:socksdeck/SocksDeck-Manager into dev. [socksdeck-com]

* Merge pull request #5634 from davodm/fix/warp-ipv4-only. [SocksDeck]

  fix(warp): drop the IPv6 address from the WARP profile on IPv4-only hosts

* Fix(install): skip the IPv6 address probe when the kernel has IPv6 off. [davodm]

* Fix(ipv6): one IPv6 check for WARP and the firewall. [davodm]

  - Move warp_host_has_ipv6 to services/warp/utils.sh and use it in the sing-box
    WARP too: it only probed ipv6.google.com and ignored disable_ipv6=1.
  - firewall has_ipv6(): /proc/sys/net/ipv6 exists even with disable_ipv6=1, so
    ip6tables rules were still attempted on IPv4-only servers.

* Fix(warp): drop the IPv6 address from the WARP profile on IPv4-only hosts. [davodm]

  wgcf writes 'Address = 172.16.0.2/32, 2606:...' on one line; the old sed needed
  4+ hex chars right after 'Address = ' so it never matched, and wg-quick@warp
  failed with 'IPv6 is disabled on this device'. Strip only the IPv6 entry.

  Also keep the previous account when wgcf register fails (429), instead of
  ending with no account at all.

* Merge pull request #5637 from 2Grey/fix/docker-user-front-assets. [SocksDeck]

  fix(docker): build and ship the user frontend

* Fix(docker): include the built user frontend in the image. [Sergey Ryazanov]

* Merge pull request #5639 from 2Grey/fix/docker-systemctl-try-reload. [SocksDeck]

  fix(docker): support try-reload-or-restart in systemctl

* Fix(docker): support try-reload-or-restart in systemctl. [Sergey Ryazanov]

* Enhance installation script to support Docker mode. [socksdeck-com]

* Enhance domain change handling. [socksdeck-com]


## v14.0.1 (2026-10-18)

### Other

* Improve update script stability and enhance file copying mechanism. [socksdeck-com]


## v14.0.0 (2026-10-18)

### New

* Add latest version of socksdeck-core. [socksdeck-com]

* Add wiregaurd proxy generator. [socksdeck-com]

### Fix

* Dev upgrade. [socksdeck-com]

* Improve version handling in socksdeck_installer.sh and get_commit_version function. [socksdeck-com]

* Enable logging for socksdeck-core service output and errors. [socksdeck-com]

* Update permissions for apply_users.sh script. [socksdeck-com]

* Enhance error handling and validation in replace_variables.sh and utils.sh. [socksdeck-com]

  - Added validation for current.json to ensure it contains valid domain and configuration data before applying changes.
  - Improved handling of SSL certificate removal to prevent accidental deletion when no domains are present.
  - Updated socksdeck-http-api function to handle missing API path and key gracefully.
  - Introduced a temporary file mechanism in reload_all_configs to ensure safe updates to current.json.

* Update disable_all_services function to exclude 'old' directories from service disabling. [socksdeck-com]

### Other

* Add experimental Docker installation documentation and update main changes. [socksdeck-com]

  - Introduced a new `DOCKER.md` file detailing the experimental Docker support for SocksDeck Manager, including installation instructions and runtime limitations.
  - Updated `main_changes.md` to reflect Docker support as experimental and provide quick installation commands.
  - Enhanced error handling in `install.sh` for certificate issuance during installation.
  - Updated submodule reference in `services/panel/src`.

* Refactor WARP WireGuard account management and enhance data handling. [socksdeck-com]

  - Updated `ensure_warp_data_links` to prevent overwriting valid accounts with broken ones.
  - Introduced `reset_warp_wireguard_account` to manage account resets more effectively.
  - Improved error handling and account registration logic in `run.sh` and `run.sh.j2`.
  - Added a new helper function `_restart_warp_wireguard` for cleaner service management.

* Add socksdeck-core package entries to packages.lock and update submodule reference in panel/src. [socksdeck-com]

* Enhance service management scripts for robustness. [socksdeck-com]

* Update docker-init.sh and install.sh scripts for improved UI build checks and systemctl commands. [socksdeck-com]

  - Enhanced docker-init.sh to check for both admin and user UI builds, updating the warning message accordingly.
  - Modified install.sh to ensure that disabling rpcbind services does not fail if they are missing, improving script robustness.
  - Updated submodule reference in services/panel/src.

* Enhance WARP WireGuard account management in utils.sh. [socksdeck-com]

* Enhance documentation and scripts for user UI integration. [socksdeck-com]

  - Updated AGENTS.md to specify the location for user UI changes.
  - Revised DEVELOPMENT.md to clarify the build process for both admin and user UIs.
  - Added a new function in utils.sh for building the user UI, alongside the existing admin UI build function.
  - Modified the install_panel_from_git function to ensure it clones submodules correctly.

* Add Clash Meta installation and package management. [socksdeck-com]

  - Updated .gitignore to include Clash Meta files.
  - Modified install.sh to add Clash Meta as an installation task.
  - Added package lock entries for Clash Meta binaries.
  - Created add_version.sh for managing Clash package versions.
  - Implemented install.sh for Clash Meta to handle binary downloads and setup.

* Services/socksdeck-core/install.sh always exits with code 3 after a download: version is never recorded, tor is never installed. [socksdeck-com]

* Firewall/utils.sh add2iptables / add2ip6tables insert the rule even when it already exists (A || B && C precedence) [socksdeck-com]

* Installer hides failures: step exit codes are lost in install.sh, and update_from_github treats a failed download as a successful update. [socksdeck-com]

* Restart.sh / status.sh / uninstall.sh: services/**/*.service without globstar misses nested units (telemt, warp) and wg-quick@socksdeckwg. [socksdeck-com]

* Service install scripts: mysql loses the "new password" flag in a subshell. [socksdeck-com]

* Refactor: standardize package management commands across scripts. [socksdeck-com]

  - Replaced `apt` with `apt-get` in various scripts for consistency.
  - Updated uninstall and installation scripts to ensure uniformity in package management commands.
  - Enhanced error handling and connectivity checks in the warp and xray service scripts.

* Chore: update cli-progress dependency to version 3.0.2. [socksdeck-com]

* Refactor: cli progress. [socksdeck-com]

* Refactor(redis): streamline log file management in installation scripts. [socksdeck-com]

* Refactor: update lock file management and clean up deprecated logs. [socksdeck-com]

  - Moved lock files from data directory to runtime directory at /run/socksdeck/locks.
  - Removed old error lock files and logs from the data directory to streamline file management.
  - Updated scripts to reflect new lock file location and permissions.

* Refactor: update certificate management and remove deprecated nginx and acme.sh services. [socksdeck-com]

  - Changed directory structure for SSL certificates from `/opt/socksdeck-manager/data/ssl` to `/opt/socksdeck-manager/data/cert`.
  - Updated installation scripts to handle certificate issuance directly through the panel, removing reliance on deprecated acme.sh.
  - Removed old nginx service configurations and scripts, streamlining the service management process.
  - Enhanced the handling of certificate renewals and ensured proper permissions for new directories.
  - Cleaned up legacy code and improved overall script organization.

* Fix(haproxy): replace stop/start with restart for improved service management. [socksdeck-com]

* Fix(firewall): add OUTPUT chain rule for local connections in redirect_domain_ports function. [socksdeck-com]

* Feat(acme.sh): add function to merge legacy account configuration and ensure data directory migration. [socksdeck-com]

* Enhance panel reload on apply, Telegram Proxy installation logic and improve DNS Proxy configuration. [socksdeck-com]

* Merge branch 'dev' of github.com:socksdeck/SocksDeck-Manager into dev. [socksdeck-com]

* Merge pull request #5598 from allanchan339/fix/migrate-layout-stop-old-services. [SocksDeck]

  fix: stop old-layout services during migration so socksdeck-core can start

* Fix(status): probe socksdeck-core socks port for the Global IP check. [Allan Chan]

  The server-side local socks5 listener lives in socksdeck-core
  (127.0.0.1:2000, see socksdeck-core/server/base/builtin_inbounds.j2;
  services/socksdeck-core is installed unconditionally). xray has no server-side
  socks inbound in v13+, so with core_type=xray the Global IP check probed
  127.0.0.1:1234 where nothing listens and printed nothing.

* Fix(migrate_layout): stop old-layout services before moving their directories. [Allan Chan]

  The migration moves singbox/, socksdeck-panel/, other/, ... to old/ before
  stopping their services, so the unit symlinks in /etc/systemd/system become
  dangling. After that systemctl can no longer load the old units and
  [ -e .../socksdeck-singbox.service ] is false for a dangling symlink, so the
  old processes stay alive while no unit can manage them anymore.

  On a host that has not rebooted since the old layout was installed, the
  leftover socksdeck-singbox process keeps 127.0.0.1:2000/2001 bound, so the new
  socksdeck-core fails with "listen tcp 127.0.0.1:2000: bind: address already in
  use" and enters a Restart=always loop (systemctl shows "activating
  (auto-restart)"). The old dnstm router and panel background-tasks units are
  left orphaned the same way.

  stop_old_units() now runs before anything is moved. It walks the unit symlinks
  we own: canonical target inside the socksdeck tree (including the legacy
  /opt/socksdeck-server and /opt/socksdeck-config install dirs) but not under
  services/, plus stale multi-user.target.wants entries for the same paths.
  They are disable --nowed while they can still be resolved and their leftover
  links are removed. readlink -m is used so already-dangling links are still
  recognized, and rename_singbox_unit() now also matches dangling symlinks.
  Features that no longer exist in the new layout stop cleanly instead of being
  left as unmanageable zombie processes; everything else is reinstalled and
  re-enabled by install.sh right after.

* Speed up apply config and remove deprecated telegram proxies. [socksdeck-com]

* Refactor: update firewall service by removing old template and adding new run script. [socksdeck-com]

* Remove old templates and depricate socksdeck-cli. [socksdeck-com]

* Merge branch 'dev' of github.com:socksdeck/SocksDeck-Manager into dev. [socksdeck-com]

* Merge pull request #5584 from fakoor/patch-2. [SocksDeck]

  Enhance docker-installer.sh to manage docker.env and build/pull

* Fix typo in docker installer script. [Al]

  Fix typo correct file name is docker.env

* Enhance docker-installer.sh to manage docker.env and build/pull. [Al]

  Added logic to create and update docker.env with random passwords for MySQL and Redis while keeping the pre-existing connection string URIs intact

* Merge pull request #5597 from hajilouali/claude/stoic-cerf-tjx5ul. [SocksDeck]

  fix(dns_proxy): make DNSTT/Slipstream/MasterDNS tunnels actually start

* Fix(dns_proxy): make DNSTT/Slipstream/MasterDNS tunnels actually start. [Claude]

  Found while bringing up DNS tunnels on a 13.0.3 server; none of them
  could start with the shipped scripts.

  - installers: run each sub-installer from its own directory, so the
    binaries land where run-instance.sh looks for them (they were all
    downloaded into services/dns_proxy/).
  - installers: force the download when the binary is missing. packages.db
    lives in data/ and survives a release upgrade that replaces services/,
    so download_package kept answering "already downloaded".
  - router unit: dnstm's -C takes a config directory (<dir>/config.json),
    not the dnstm.json file, and the binary lives in services/dns_proxy/,
    not dnstt/. run.sh now renders generated/dnstm/config.json and always
    restarts the router, since dnstm only reads its routes at startup.
  - router config: work around the panel base template always emitting
    listen 127.0.0.1:53 (has_domains is set inside a Jinja loop and never
    escapes it), which made the router unreachable from outside.
  - run.sh: stop chowning generated/dns_proxy and dnstm.json to dns_proxy.
    That locked socksdeck-panel out of the tree it rewrites on every dump.
    Keep socksdeck-panel as owner with group dns_proxy for the tunnels.
  - run.sh: move sidecars the panel writes as <proto>/<slug> files into
    <proto>/<slug>/args (server_config.toml for masterdns), the layout the
    units read.
  - masterdns: write encrypt_key.txt from master_dns_encrypt_key, cut to
    the length DATA_ENCRYPTION_METHOD needs. The 64-char panel key is
    rejected and replaced by a random one, so clients could never match.
  - masterdns: pin the amd64 server build; amd64 pointed at the 32-bit
    X86 zip.
  - run-instance.sh: skip blank and comment lines in args.
  - instances: restart on every run so new args and keys apply.
  - dnstt unit: make the unused server.key ReadOnlyPaths optional.

* Feat: add telemt package version 3.5.14 for amd64 and arm64 architectures. [socksdeck-com]

* Refactor: streamline bashrc menu management functions. [socksdeck-com]

* Feat: enhance stream support and update service configuration. [socksdeck-com]

* Refactor: enhance apply_users script for improved logging and service management. [socksdeck-com]

  - Added logging for output and errors in apply_users.sh, directing them to apply-users.out.log and apply-users.err.log.
  - Refactored the apply_users function to streamline user config dumping and service reloading.
  - Introduced run_logged function to encapsulate logging behavior for command execution.

* Feat: update socksdeck-core installation script to include Tor package management. [socksdeck-com]

  - Added installation of the Tor package to the socksdeck-core installation script.
  - Included a command to disable the Tor service immediately after installation.

* Refactor: streamline user permission management across scripts. [socksdeck-com]

* Faster apply users. [socksdeck-com]

* Move  telemt configuration to core. [socksdeck-com]

* Feat: improve WireGuard profile installation and permissions management. [socksdeck-com]

  - Introduced a new function to handle the installation of the WireGuard profile, ensuring proper permissions and group ownership.
  - Updated the installation script to set appropriate permissions for the WireGuard configuration file, enhancing security and compliance with AppArmor restrictions.
  - Removed redundant symlink creation in favor of direct file copying for better clarity and reliability.

* Feat: enhance IPv6 management in firewall and installation scripts. [socksdeck-com]

* Refactor: update firewall script to dynamically manage public ports. [socksdeck-com]

  - Removed hardcoded port allowances for WireGuard and Shadowsocks, replacing them with a dynamic approach that reads from public_ports.
  - Deprecated the old ssh_server_port setting, integrating SSH server functionality into the public_ports management.
  - Enhanced clarity and maintainability of the firewall configuration by consolidating port management logic.

* Feat: enhance run_isolated function to support waiting for active services. [socksdeck-com]

  - Added a wait_if_active parameter to the run_isolated function, allowing it to wait for an active service to finish before executing the command.
  - Updated the run function to pass the new parameter when calling run_isolated.
  - Modified the apply_users command to utilize the wait_if_active feature for better command execution management.

* Change warp mtu to 1320. [socksdeck-com]

* Feat: refactor firewall management and introduce domain port redirection. [socksdeck-com]

  - Moved firewall-related functions to a new utility script for better organization and maintainability.
  - Added functionality to redirect domain-specific TLS and HTTP ports to standard ports (443 and 80).
  - Updated the main firewall script to utilize the new utility functions, enhancing clarity and separation of concerns.

* Feat: implement parallel task execution in installation script. [socksdeck-com]

  - Added functions to manage parallel execution of installation tasks, improving efficiency during setup.
  - Introduced progress tracking for each task, providing real-time feedback on installation status.
  - Refactored existing installation steps to utilize the new parallel execution framework, enhancing overall performance.

* Feat: add port owner command to retrieve processes listening on a specified TCP port. [socksdeck-com]

* Feat: enhance UI build process and memory management. [socksdeck-com]

* Feat: add Node.js download and installation logic for Admin UI builds. [socksdeck-com]

* Feat: add temporary swap file management for UI builds. [socksdeck-com]

  - Introduced functions to create and remove a temporary swap file during the Admin UI build process to prevent out-of-memory errors on low-resource systems.
  - Updated the build process to check available memory and add swap as needed, enhancing reliability during UI builds.
  - Modified the installation script to ensure proper cleanup of temporary resources after the build.

* Feat: implement backup directory management for socksdeck-panel. [socksdeck-com]

  - Added a new function to ensure the backup directory for socksdeck-panel is created with appropriate ownership and permissions.
  - Integrated the backup directory setup into the main backup script to prevent permission issues during backup operations.

* Feat: integrate Admin V2 UI build process into Docker setup. [socksdeck-com]

  - Added a new Docker build stage for the Admin V2 UI, ensuring it is built and included in the final image without Node.js.
  - Updated .dockerignore to exclude local build artifacts and unnecessary directories.
  - Enhanced the Makefile to retain node_modules during the build process if specified.
  - Implemented checks in the installer script to ensure the Admin UI bundle is present after building the image.
  - Introduced utility functions for building the Admin UI and installing the panel from GitHub, streamlining the installation process.

* Refactor: improve SSL certificate management in replace_variables.sh. [socksdeck-com]

  - Updated logic to remove certificates for domains no longer present in the panel, ensuring only valid certificates are retained.
  - Introduced handling for self-signed certificates with names longer than 64 characters.
  - Cleaned up the known domains file after processing to maintain a tidy environment.

* Feat: add certificate validation and renewal logic in cert_utils.sh. [socksdeck-com]

  - Introduced functions to determine if a certificate is self-signed, covers a domain, and is current for renewal.
  - Added logic to skip renewal if the existing certificate is still valid.
  - Defined renewal timeframes for IP and domain certificates to enhance management of SSL certificates.

* Enhanced generate_warp_wireguard_config function to include temporary file handling for safer configuration updates. [socksdeck-com]


## v13.0.2 (2026-09-26)

### Other

* Fix not disabling old  services. [socksdeck-com]


## v13.0.0 (2026-09-26)

### New

* Multi-node, installation speed up,fix:bug. [socksdeck-com]

* Add masterdns,slipstream and vaydns multidomain multi protocols. [socksdeck-com]

* Add docker working. [socksdeck-com]

### Fix

* Enhance nginx installation script for better distro detection. [socksdeck-com]

  - Improved the logic for determining the distribution codename to prevent malformed sources.list entries on minimal images.
  - Added error handling to skip adding the nginx repository if the distro codename cannot be detected, ensuring smoother installation processes.

* Refactor TLS store synchronization in ACME scripts. [socksdeck-com]

  - Replaced direct calls to socksdeck-panel-cli sync-tls-store with a new sync_tls_store function for improved consistency and maintainability.
  - Updated relevant scripts to source the new utils.sh file, ensuring all necessary functions are available.
  - Enhanced the get_cert and run scripts to utilize the new synchronization method, streamlining the certificate installation process.

* Update socksdeck-mysql service reference in utility functions. [socksdeck-com]

  - Added socksdeck-mysql to the list of services in the check_socksdeck_panel function to ensure proper handling during panel checks.

* Improve MySQL installation script and utility functions. [socksdeck-com]

  - Added error handling to the MySQL configuration step to abort if configuration fails.
  - Included a command to reset the status of the MariaDB service to clear any failed states.
  - Enhanced the MySQL configuration function to check for the existence of the configuration template before copying, providing a clearer error message if missing.

* Mysql. [socksdeck-com]

* Update base URL for beta branch and improve post-update task handling. [socksdeck-com]

* Ensure MySQL service is running in non-Docker mode. [socksdeck-com]

* Enhance MySQL user setup by directly applying security measures via SQL commands. [socksdeck-com]

* Ensure MySQL panel user synchronization after service restart. [socksdeck-com]

* Improve port freeing logic and add wait for mysqld/mariadbd shutdown. [socksdeck-com]

* Sudo issue in ubuntu 26. [socksdeck-com]

* Allow 'develop' branch in download script. [socksdeck-com]

* Update script. [socksdeck-com]

* Installer issue rm data. [socksdeck-com]

* Apply config. [socksdeck-com]

* Bug. [socksdeck-com]

* Name. [socksdeck-com]

* Sudoer docker. [socksdeck-com]

* Haproxy installation. [socksdeck-com]

### Other

* Chore: update .gitignore to include additional files and directories. [socksdeck-com]

  - Added 'tests', 'common/__pycache__', and '*.pyc' to .gitignore for better management of generated files and directories.
  - Ensured 'node_modules' remains ignored to prevent unnecessary clutter in the repository.

* Chore: update VSCode configuration for improved development workflow. [socksdeck-com]

  - Added new debug configurations for "Debug current file" and "Admin V2 Dev: Flask (backend)".
  - Updated paths in existing configurations to reflect the new project structure.
  - Introduced new tasks for building and developing the Admin V2 frontend.
  - Enhanced settings for Python linting and formatting with Ruff integration.

* Refactor: update download and installation scripts for improved compatibility and structure. [socksdeck-com]

  - Simplified the download.sh script to enhance backward compatibility with versioning.
  - Adjusted the base URL logic for downloading scripts based on branch and version.
  - Improved error handling during script downloads and execution.
  - Updated socksdeck_installer.sh to accommodate changes in script locations and ensure proper installation flow.

* Chore: update docker-compose and installation scripts for improved functionality. [socksdeck-com]

  - Updated docker-compose.yml to include persistent data volume and restart policy for the SocksDeck Manager service.
  - Added error handling and improved installation logic in masterdns scripts to ensure proper binary management and permissions.
  - Enhanced rust-rpxy-l4 service management to enable it immediately while ensuring it only restarts when necessary, preventing connection drops.

* Feat: implement socksdeck-mysql service and configuration. [socksdeck-com]

  - Added a new systemd service unit for SocksDeck's MariaDB, ensuring proper management and isolation of the database service.
  - Created a dedicated MySQL configuration file to handle database settings independently from the default MariaDB configuration.
  - Updated installation script to include the new service setup and ensure proper initialization of the MySQL data directory.
  - Enhanced utility functions to manage AppArmor profiles and legacy paths for improved security and compatibility.

* Chore: update subproject commit reference in panel service. [socksdeck-com]

* Chore: rename services/socksdeck-panel to services/panel. [socksdeck-com]

  Update all references to the panel's service directory across
  scripts, CI workflows, the Makefile, .gitmodules, and editor configs
  to match.

* Use flock  for locks. [socksdeck-com]

* Chore: update subproject commit reference in socksdeck-panel. [socksdeck-com]

* Restructure. [socksdeck-com]

* Update. [socksdeck-com]

* Update for more concurrent requests. [socksdeck-com]

* Refactor: remove background tasks service and update socksdeck-panel service configuration. [socksdeck-com]

* FixL mysql. [socksdeck-com]

* Chore: update configuration paths and improve data directory management for services. [socksdeck-com]

* Upgrade nginx to 1.30. [socksdeck-com]

* Refactor: update certificate synchronization logic in acme scripts. [socksdeck-com]

* Timeout if there is an error. [socksdeck-com]

* Update warp to 2.2.31. [socksdeck-com]

* Refactor: improve socksdeck panel restart logic and update install script. [socksdeck-com]

* Working version. [socksdeck-com]

* Add sync config and all proxy supports. [socksdeck-com]

* Remove not needed errors. [socksdeck-com]

* Revert http proxy. [socksdeck-com]

* Add vless encryption, flow, insecure, http tcp none reality tcp, and much more. [socksdeck-com]

* Update. [socksdeck-com]

* Better docker support. [socksdeck-com]

* Add reset password and admin link. [socksdeck-com]

* Fix bug. [socksdeck-com]

* Fix need account for letsencrypt. [socksdeck-com]

* Fix install issue. [socksdeck-com]

* Update. [socksdeck-com]

* Early beta. [socksdeck-com]

* Feat: add rust-rpxy-l4 SNI proxy support and update installation scripts. [socksdeck-com]

* Update. [socksdeck-com]

* Update. [socksdeck-com]

* Update. [socksdeck-com]


## v12.3.2 (2026-05-29)

### Other

* Update xray. [socksdeck-com]


## v12.3.1 (2026-05-26)

### Fix

* Domain add issue. [socksdeck-com]


## v12.3.0 (2026-04-28)

### New

* Add vaydns and update telemt. [socksdeck-com]

* Add dnstt. [socksdeck-com]

### Fix

* No Dockerfile when install stable version with docker. [Yusheng]

  [Installing SocksDeckManager using Docker](https://socksdeck.com/manager/installation-and-setup/Install-SocksDeck-using-Docker/)

* Bug. [socksdeck-com]

* Issue. [socksdeck-com]

* Bug. [socksdeck-com]

### Other

* Merge branch 'main' into dev. [socksdeck-com]

* Merge pull request #5303 from yshngg/patch-1. [SocksDeck]

  fix: no Dockerfile when install stable version with docker

* Merge branch 'beta' of github.com:socksdeck/SocksDeck-Manager into beta. [socksdeck-com]

* Update vaydns. [socksdeck-com]

* Update vaydns to 0.2.4. [socksdeck-com]


## v12.0.0 (2026-02-21)

### New

* Accountable mtproxy. [socksdeck-com]

* Update quic with the latest header. [socksdeck-com]

* Add naive and mieru and update to socksdeck-core. [socksdeck-com]

### Fix

* Mtproxy. [socksdeck-com]

* Mieru naive ssh user usage iss. [socksdeck-com]

* Cert issue. [socksdeck-com]

* Error in naive haproxy by disabling it. [socksdeck-com]

* Reorder script for redis installation to process service management and password configuration first. [Allan Chan]

### Other

* Upgrade acme.sh. [socksdeck-com]

* Temporary fix for naive. [socksdeck-com]

* Sperate quic and http mode due to exception in haproxy. [socksdeck-com]

* Add better support  for acme. [socksdeck-com]

* Add ssh integrated uot. [socksdeck-com]

* Update core. [socksdeck-com]

* Merge pull request #5239 from SfMustafa/fix/acme-fallback-logic. [SocksDeck]

  prevent installcert when acme issue fails

* Prevent installcert when acme issue fails. [SfMustafa]

  Previously, if acmecmd --issue failed (e.g. challenge verification error), the script still proceeded to run acme.sh --installcert.

  This caused errors like missing fullchain.cer, because the certificate was never successfully issued.

  This patch adds a simple check for the final err value after issuing the certificate (including ZeroSSL fallback). If issuing fails, the script skips installcert and falls back to generating a self-signed certificate.

  No functional changes to the success path. Only prevents invalid install attempts after failure.

* Merge pull request #5233 from Alighaemi9731/chore/bump-panel-submodule-tls-fragment-packets-latest. [SocksDeck]

  chore(panel): bump submodule for TLS fragment packets support (latest base)

* Chore(panel): bump submodule for tls fragment packets support (latest base) [Ali]

* Merge pull request #5230 from SfMustafa/fix/acme-fallback-logic. [SocksDeck]

  Fix double certificate issuance logic in get_cert

* Fix double certificate issuance logic in get_cert. [SfMustafa]

  Previously, the script always attempted a second certificate issuance without checking the result of the first one, which could override a successful Let's Encrypt certificate with a fallback CA.

  Now, ZeroSSL is only used as a fallback if Let's Encrypt fails and the domain is allowed. This makes the behavior deterministic and prevents unnecessary duplicate issuance attempts.

* Update singbox and xray. [socksdeck-com]

* Update singbox. [socksdeck-com]

* Merge pull request #5045 from moham96/fix-sysctl. [SocksDeck]

  Fix sysctl

* Fix sysctl changing ip_local_port_range to range smaller than 32768 causes frequent connection problems. [Mohammad]

* Merge pull request #5159 from allanchan339/dev. [SocksDeck]

* Merge pull request #5225 from SfMustafa/Fix-package-lock-bug. [SocksDeck]

  Fix wgcf download duplication and update hash and Update package.lock

* Merge branch 'dev' into Fix-package-lock-bug. [SocksDeck]

* Merge pull request #5222 from SfMustafa/fix-packages-lock. [SocksDeck]

  Update packages.lock

* Update packages.lock. [SfMustafa]

  Updated common/packages.lock to reflect the correct package versions.
  No other files were changed.

* Merge pull request #5221 from Alighaemi9731/chore/bump-panel-submodule-ech. [SocksDeck]

  chore(submodule): bump panel for ECH support

* Chore(submodule): bump panel with init_db ECH backfill fix. [Ali]

* Chore(submodule): bump panel with ECH migration fix. [Ali]

* Chore(submodule): bump panel for ECH support and UI labels. [Ali]

* Fix wgcf download duplication and update hash.Update packages.lock. [SfMustafa]

  The wgcf binary was being downloaded twice.

  Changes:
  - Removed the old wgcf download logic.
  - Added the updated wgcf binary.
  - Updated the hash to match the new wgcf version.

  This removes duplication and ensures the correct binary and checksum are used.

* Update packages.lock. [SfMustafa]

  update wgcf version and fix hash codes.


## v11.0.15 (2026-01-25)

### Fix

* Cert bug. [socksdeck-com]


## v11.0.14 (2026-01-24)

### Fix

* Cert renewal, add ip cert support. [socksdeck-com]


## v11.0.13 (2025-09-12)

### Other

* Update warp api with latest cf changes. [socksdeck-com]


## v11.0.10 (2025-07-12)

### Fix

* Routing in singbox. [socksdeck-com]


## v11.0.8 (2025-07-11)

### Other

* Make sure using py313 in all cases. [socksdeck-com]


## v11.0.7 (2025-07-11)

### Other

* Update. [socksdeck-com]


## v11.0.6 (2025-07-11)

### Fix

* Issue python not detected in some cases. [socksdeck-com]


## v11.0.5 (2025-07-11)

### Fix

* Installer. bug. [socksdeck-com]


## v11.0.4 (2025-07-11)

### Other

* Merge branch 'main' of github.com:socksdeck/SocksDeck-Manager. [socksdeck-com]

* Merge pull request #4999 from socksdeck/dev. [SocksDeck]

  update

* Update release script. [socksdeck-com]


## v11.0.3 (2025-07-11)

### New

* Add singbox unified proxy. [socksdeck-com]

### Other

* Update socksdeck cli. [socksdeck-com]

* Fix tgo installation. [socksdeck-com]


## v11.0.2 (2025-07-10)

### Fix

* Download script. [socksdeck-com]


## v11.0.1 (2025-07-10)

### Fix

* Temporary way for issue. [socksdeck-com]

* Release installer. [socksdeck-com]

### Other

* Merge branch 'main' into dev. [socksdeck-com]

* Merge branch 'dev' [socksdeck-com]

* Merge pull request #4998 from socksdeck/beta. [SocksDeck]

  10.86.0

* Merge branch 'beta' into dev. [socksdeck-com]

* Merge branch 'main' into beta. [SocksDeck]

* Merge pull request #4902 from tesilaaliset/tesi/fix_update. [SocksDeck]

  add `clang` to dependencies

* Add `clang` to dependencies. [tesla]

* Add timeout workflow. [socksdeck-com]

* Update socksdeck_installer.sh. [SocksDeck]

* Merge pull request #4889 from tesilaaliset/main. [SocksDeck]

  downgrade the marshmallow because of api_flask is not supporting v4

* Downgrade the marshmallow because of api_flask is not supporting v4. [tesla]


## v11.0.0 (2025-07-10)

### Other

* Update dl script. [socksdeck-com]


## v10.86.4 (2025-07-10)

### Fix

* Update. [socksdeck-com]


## v10.86.2 (2025-07-10)

### Other

* Upgrade release installation. [socksdeck-com]


## v10.86.1 (2025-07-10)

### Fix

* Timezone issue. [socksdeck-com]

* Bug. [socksdeck-com]

* Bug. [socksdeck-com]

* Update script. [socksdeck-com]

* Issue. [socksdeck-com]

* Beta. [socksdeck-com]

* Beta installer. [socksdeck-com]

* Beta installer. [socksdeck-com]

* Beta bug. [socksdeck-com]

* Docker. [socksdeck-com]

* Beta version. [socksdeck-com]

* Fixed location. [socksdeck-com]

* Docker issue, disable auto update by env variable. [socksdeck-com]

* Installation bug. [socksdeck-com]

* Bug. [socksdeck-com]

* Systemd issue. [socksdeck-com]

* Docker installation. [socksdeck-com]

* Docker installation. [socksdeck-com]

* Installer issue. [socksdeck-com]

* Bug. [socksdeck-com]

* Bug. [socksdeck-com]

* Python installation multiuser. [socksdeck-com]

* Bug. [socksdeck-com]

* Correct timezone for Russia in script. [Tesla]

  The timezone for Russia was previously set to 'Asia/Moscow', which is incorrect.
  Updated the script to use 'Europe/Moscow' to correctly reflect the timezone.

### Other

* Add support for reality tcp remove old configs. [socksdeck-com]

* Add retry for instllation. [socksdeck-com]

* Refactor haproxy and xray configs. [socksdeck-com]

* Add urlencode. [socksdeck-com]

* Introcude to xhttp. [socksdeck-com]

* Refactor haproxy. [socksdeck-com]

* Update to haproxy 3.2. [socksdeck-com]

* Add routing of forbidden site for warp in singbox. [socksdeck-com]

* Upgrade to xray 25.6.8. [socksdeck-com]

* Fix proxy status page. [socksdeck-com]

* Add clang dependency. [socksdeck-com]

* Update release script. [socksdeck-com]

* Merge branch 'dev' into beta. [socksdeck-com]

* Update release script. [socksdeck-com]

* Merge pull request #4878 from tesilaaliset/fix/fix_dev_installation. [SocksDeck]

  Download dev version when using dev

* Download dev version when using dev. [tesla]

* Merge pull request #4877 from tesilaaliset/fix/fix_using_313_always. [SocksDeck]

  Update and using 313 for apply_config and else.

* Update and using 313 for apply_config and else. [tesla]

* Merge branch 'dev' into beta. [socksdeck-com]

* Merge pull request #4873 from socksdeck/dev. [SocksDeck]

  10.85.0b4

* Merge pull request #4872 from socksdeck/dev. [SocksDeck]

  update to 10.85.0b2

* Merge pull request #4869 from tesilaaliset/update/update-docker-installation. [SocksDeck]

  if it's dev or development, clone the project, build it and deploy it…

* If it's dev or development, clone the project, build it and deploy it using docker compose. else, use the default way. [tesla]

* Merge pull request #4868 from tesilaaliset/update/update_docker_image. [SocksDeck]

  Update Docker image ubuntu from 22 to 24

* Update Docker image ubuntu from 22 to 24. [tesla]

* Merge pull request #4867 from tesilaaliset/fix/fix-ha-proxy-installation. [SocksDeck]

  Fix installation of haproxy based on ubuntu version.

* Fix installation of haproxy based on ubuntu version. [tesla]

* Merge pull request #4866 from tesilaaliset/fix/fix-docker. [SocksDeck]

  Using version 313 when we are on dev or docker

* Using version 313 when we are on dev or docker. [tesla]

* Merge pull request #4865 from tesilaaliset/fix/fix_docker. [SocksDeck]

  Fixing systemctl problem

* Fix install.sh to install xray if mode is docker-install. [tesla]

* Changes: 1. copy docker.env to .env for docker-compose compatibility. 2. Do not use systemctl and run things when we are building docker image. 3. remove apply config when we are building image. [tesla]

* Fixing systemctl problem. [root]

* Merge pull request #4864 from tesilaaliset/update/update_ha_proxy. [SocksDeck]

  Upgrade HAProxy from 3.0 to 3.1

* Upgrade HAProxy from 3.0 to 3.1. [root]

  - Updated installation to target HAProxy 3.1 via vbernat/haproxy-3.1 PPA

* Imporved docker installation. [socksdeck-com]

* Revert changes. [socksdeck-com]

* Fix bug. [socksdeck-com]

* Fix bug. [socksdeck-com]

* Fix bug. [socksdeck-com]

* Update python to 3.13. [socksdeck-com]

* Improve haproxy performance by using map. [socksdeck-com]

* Improve h2 support. [socksdeck-com]

* Merge pull request #4849 from tesilaaliset/fix/fix_relase_bugs. [lymanjre]

* Merge branch 'main' into fix/fix_relase_bugs. [Tesla]

* Merge pull request #4848 from tesilaaliset/fix/fix_relase_bugs. [lymanjre]

* Update. [Tesla]

* Merge branch 'main' into fix/fix_relase_bugs. [Tesla]

* Reduce workers in celery. [socksdeck-com]

* Merge pull request #4842 from tesilaaliset/fix/fix_relase_bugs. [lymanjre]

* 1. **VLESS gRPC (h2-vless-grpc-new)**    ```    Migrate h2-vless-grpc-new from gRPC to XHTTP stream-up H2. [Tesla]

  Replace network: "grpc" with network: "xhttp" and update to xhttpSettings with mode: "stream-up" to address gRPC deprecation warning. Preserve Unix socket and VLESS settings. Ref: Xray-core v24.11.21 release notes, issue #4113.
     ```

  2. **VLESS gRPC Proxy (h2-vless-grpc-proxy)**
     ```
     Migrate h2-vless-grpc-proxy from gRPC to XHTTP stream-up H2

     Switch network: "grpc" to network: "xhttp", replace grpcSettings with xhttpSettings (mode: "stream-up"), and retain tcpSettings with acceptProxyProtocol. Ref: Xray-core v24.11.21 release notes, issue #4113.
     ```

  3. **VMess gRPC (h2-vmess-grpc-new)**
     ```
     Migrate h2-vmess-grpc-new from gRPC to XHTTP stream-up H2

     Update network: "grpc" to network: "xhttp", replace grpcSettings with xhttpSettings (mode: "stream-up"), and keep VMess settings intact. Ref: Xray-core v24.11.21 release notes, issue #4113.
     ```

  4. **VMess gRPC Proxy (h2-vmess-grpc-proxy)**
     ```
     Migrate h2-vmess-grpc-proxy from gRPC to XHTTP stream-up H2

     Change network: "grpc" to network: "xhttp", replace grpcSettings with xhttpSettings (mode: "stream-up"), and preserve tcpSettings with acceptProxyProtocol. Ref: Xray-core v24.11.21 release notes, issue #4113.
     ```

  ---

  5. **VLESS WS (vless-ws-new)**
     ```
     Migrate vless-ws-new from WebSocket to XHTTP stream-up H2

     Replace network: "ws" with network: "xhttp", update to xhttpSettings (mode: "stream-up"), move acceptProxyProtocol to tcpSettings, and retain sniffing. Ref: Xray-core v24.11.21 release notes, issue #4113.
     ```

  6. **Trojan WS (trojan-ws-new)**
     ```
     Migrate trojan-ws-new from WebSocket to XHTTP stream-up H2

     Switch network: "ws" to network: "xhttp", replace wsSettings with xhttpSettings (mode: "stream-up"), move acceptProxyProtocol to tcpSettings, and keep Trojan settings. Ref: Xray-core v24.11.21 release notes, issue #4113.
     ```

  7. **VMess WS (vmess-ws-new)**
     ```
     Migrate vmess-ws-new from WebSocket to XHTTP stream-up H2

     Update network: "ws" to network: "xhttp", replace wsSettings with xhttpSettings (mode: "stream-up"), move acceptProxyProtocol to tcpSettings, and preserve VMess settings. Ref: Xray-core v24.11.21 release notes, issue #4113.
     ```

  8. **Shadowsocks WS (h2-ss-ws-new-proxy)**
     ```
     Migrate h2-ss-ws-new-proxy from WebSocket to XHTTP stream-up H2

     Change network: "ws" to network: "xhttp", replace wsSettings with xhttpSettings (mode: "stream-up"), move acceptProxyProtocol to tcpSettings, and retain Shadowsocks settings. Ref: Xray-core v24.11.21 release notes, issue #4113.
     ```

  9. **Trojan WS (h2-trojan-ws-new)**
     ```
     Migrate h2-trojan-ws-new from WebSocket to XHTTP stream-up H2

     Replace network: "ws" with network: "xhttp", update to xhttpSettings (mode: "stream-up"), and keep Trojan settings with Unix socket. Ref: Xray-core v24.11.21 release notes, issue #4113.
     ```

  10. **Trojan WS Proxy (h2-trojan-ws-new-proxy)**
      ```
      Migrate h2-trojan-ws-new-proxy from WebSocket to XHTTP stream-up H2

      Switch network: "ws" to network: "xhttp", replace wsSettings with xhttpSettings (mode: "stream-up"), move acceptProxyProtocol to tcpSettings, and preserve sniffing. Ref: Xray-core v24.11.21 release notes, issue #4113.
      ```

  11. **VLESS WS (h2-vless-ws-new)**
      ```
      Migrate h2-vless-ws-new from WebSocket to XHTTP stream-up H2

      Update network: "ws" to network: "xhttp", replace wsSettings with xhttpSettings (mode: "stream-up"), and retain VLESS settings with Unix socket. Ref: Xray-core v24.11.21 release notes, issue #4113.
      ```

  12. **VLESS WS Proxy (h2-vless-ws-new-proxy)**
      ```
      Migrate h2-vless-ws-new-proxy from WebSocket to XHTTP stream-up H2

      Change network: "ws" to network: "xhttp", replace wsSettings with xhttpSettings (mode: "stream-up"), move acceptProxyProtocol to tcpSettings, and keep sniffing. Ref: Xray-core v24.11.21 release notes, issue #4113.
      ```

  13. **VMess WS (h2-vmess-ws-new)**
      ```
      Migrate h2-vmess-ws-new from WebSocket to XHTTP stream-up H2

      Replace network: "ws" with network: "xhttp", update to xhttpSettings (mode: "stream-up"), and preserve VMess settings with Unix socket. Ref: Xray-core v24.11.21 release notes, issue #4113.
      ```

  14. **VMess WS Proxy (h2-vmess-ws-new-proxy)**
      ```
      Migrate h2-vmess-ws-new-proxy from WebSocket to XHTTP stream-up H2

      Switch network: "ws" to network: "xhttp", replace wsSettings with xhttpSettings (mode: "stream-up"), move acceptProxyProtocol to tcpSettings, and retain sniffing. Ref: Xray-core v24.11.21 release notes, issue #4113.
      ```

  ---

  - **Consistency**: Each message follows a pattern: it identifies the config, describes the migration (gRPC or WS to XHTTP), details key changes, and references the Xray-core documentation.
  - **References**: The v24.11.21 release notes and issue #4113 are cited as they discuss the deprecation of gRPC and WebSocket in favor of XHTTP, providing context for these changes.
  - **Flexibility**: If you’re using a different versioning system or need adjustments (e.g., adding ticket numbers), let me know!

* Fix trojan and h2 vless problems on rendering. [Tesla]

* Fix trojan and h2 vless problems on rendering. [Tesla]

* Merge branch 'main' into fix/fix_relase_bugs. [Tesla]

* Merge pull request #4838 from tesilaaliset/fix/fix_relase_bugs. [lymanjre]

* Update splithttp (XHTTP) configurations. and changes. [Tesla]

* Add new version for handling v2rayng and h3 and h2 working on client. [Tesla]

* Update the common to fix reality_h2 problem. [Tesla]

* Update the socksdeck panel installation to install from source. [Tesla]

* Merge pull request #4803 from JeelsBoobz/patch-1. [SocksDeck]

  Fix timezone typo

* Fix timezone typo. [JeelsBoobz]

* Merge pull request #4825 from tesilaaliset/fix/fix-socksdeck-cli. [lymanjre]

  Fix/fix socksdeck cli

* Merge branch 'main' into fix/fix-socksdeck-cli. [Tesla]

* Merge pull request #4820 from tesilaaliset/fix/fix-socksdeck-cli. [lymanjre]

  Update Cli run and change the usage to the config_.josn file instead …

* Merge pull request #4809 from tesilaaliset/fix_xray_reset. [lymanjre]

  Fix Haproxy configuration

* Fix Haproxy configuration. [Tesla]

* Updates. [Tesla]

* Update Cli run and change the usage to the config_.josn file instead of url due EOF JSON error. [Tesla]

* Merge pull request #4807 from tesilaaliset/fix_xray_reset. [lymanjre]

  Update and change h2 paths to the singbox

* Update and change h2 paths to the singbox. [Tesla]

* Merge pull request #4798 from tesilaaliset/fix_xray_reset. [lymanjre]

  Fix xray_reset on apply_users mode.

* Fix xray_reset on apply_users mode. [Tesla]

* Merge pull request #4797 from tesilaaliset/update_xray_25. [lymanjre]

  Update xray 25

* Update configs and replace `h2` with `xhttp` [Tesla]

* Update Packages.lock and add xray25.2.21 to it. [Tesla]

* Merge pull request #4788 from tesilaaliset/fix/fix-docker-run. [lymanjre]

* Restart services due needs. [Tesla]

* Update. [Tesla]

* Merge branch 'main' into fix/fix-docker-run. [Tesla]

* Merge pull request #4787 from tesilaaliset/fix/fix-docker-run. [lymanjre]

* Merge pull request #4786 from tesilaaliset/fix/fix-docker-run. [lymanjre]

  Use Image Tag due script use the image.

* Update docker-init. [Tesla]

* Merge branch 'main' into fix/fix-docker-run. [Tesla]

* Merge pull request #4785 from tesilaaliset/fix/fix-docker-run. [lymanjre]

  Fix/fix docker run

* Improve docker. [Tesla]

* Fix docker compose. [Tesla]

* Update Docker init. [Tesla]

* Fix app.cfg and docker installer to change passwords in the app.cfg. [Tesla]

* Remove ports 53 due systemd-reslove LISTEN on it. [Tesla]

* Update docker init no-gui. [Tesla]

* Update docker-init. [Tesla]

* Use Image Tag due script use the image. [Tesla]

* Remove Duplicate 80 port in docker compose. [Tesla]

* Fix ports. [Tesla]

* Fix network_mode for socksdeck-manager. [Tesla]

* Make build. [Tesla]

* Merge pull request #4777 from tesilaaliset/fix-docker. [lymanjre]

  Fix docker

* Merge branch 'main' into fix-docker. [Tesi La]

* Merge pull request #4764 from tesilaaliset/fix/fix-docker. [lymanjre]

  Fix Docker Compose

* Fix Docker Compose port allocation issue. [Tesla]

* Merge pull request #4763 from tesilaaliset/fix/typo-in-timezone. [lymanjre]

  fix: correct timezone for Russia in script

* Update. [Tesla]

* Fix syntax error in Dockerfile. [Tesla]

* Fix typo in Dockerfile. [Tesla]

* Update Dockerfile layers. [Tesla]

* Update common intall for docker. [Tesla]

* Fix on installing redis and mysql on docker mode. [Tesla]

* Update SocksDeck panel install script for docker. [Tesla]

* Update Wiregurd installation for docker. [Tesla]

* Update common/run.sh for docker. [Tesla]


## v10.80.11 (2024-12-18)

### Fix

* Nginx installation. [socksdeck-com]


## v10.80.8 (2024-12-17)

### Changes

* Optimize background tasks. [socksdeck-com]


## v10.80.7 (2024-12-15)

### Fix

* Conflict. [socksdeck-com]


## v10.80.6 (2024-12-15)

### Fix

* Ssh libery packages. [socksdeck-com]


## v10.80.3 (2024-12-15)

### New

* Speed up cert by parallel req. [socksdeck-com]

* Use warp when needed with ssh protocol. [socksdeck-com]

* Speedup rendering configs. [socksdeck-com]

### Fix

* Bug. [socksdeck-com]

* Jinja issue. [socksdeck-com]

### Other

* Remove useless configs. [socksdeck-com]

* More consistant check of installation socksdeck panel. [socksdeck-com]

* Speed up installation. [socksdeck-com]


## v10.80.2 (2024-12-15)

### Changes

* Considering latest change in xray in routing. [socksdeck-com]

### Other

* Make status and restart in parallel with hirarchy. [socksdeck-com]

* Remove redundent. [socksdeck-com]


## v10.80.1 (2024-12-15)

### New

* Update to python 3.12. [socksdeck-com]

* Add docker install version. [socksdeck-com]

* Add docker-init for creating default folders. [socksdeck-com]

* Show status in docekr. [socksdeck-com]

* Add docker build. [socksdeck-com]

* Add docker. [socksdeck-com]

* Add background task handler. [socksdeck-com]

* Update xray apis. [socksdeck-com]

* Add reset owner password button in admin menu. [socksdeck-com]

* Reduce the installation permission. [socksdeck-com]

* Add seperate REDIS config for main and ssh usage. [socksdeck-com]

* Add host key from env variable, make consistent between differnet servers. [socksdeck-com]

* Generate xray configs in apply config to fix xray crash cold start. [socksdeck-com]

### Changes

* Add install to the menu. [socksdeck-com]

* Set socksdeck cli permission. [socksdeck-com]

### Fix

* Issue in incomplete installation. [socksdeck-com]

* New nginx installation. [socksdeck-com]

* File name issue. [socksdeck-com]

* Mariadb installation. [socksdeck-com]

* Docker installer. [socksdeck-com]

* Installation progress issue. [socksdeck-com]

* Bug. [socksdeck-com]

* Bug. [socksdeck-com]

* Mysql host. [socksdeck-com]

* Bug. [socksdeck-com]

* Singbox and nginx common data. [socksdeck-com]

* Mysql data permission. [socksdeck-com]

* Permission issues. [socksdeck-com]

* Ssh bug. [socksdeck-com]

* Bug. [socksdeck-com]

* Bug. [socksdeck-com]

* Issue in other services. [socksdeck-com]

* Bug. [socksdeck-com]

* Permissions. [socksdeck-com]

* Permissions. [socksdeck-com]

* Docker taghidd. [socksdeck-com]

* Reload issue in docker. [socksdeck-com]

* Git-submoudle. [socksdeck-com]

* Bug. [socksdeck-com]

* Bugs. [socksdeck-com]

* Bug. [socksdeck-com]

* Bug. [socksdeck-com]

* Typo. [socksdeck-com]

* Warp status. [socksdeck-com]

* Installation bug python missing. [socksdeck-com]

* Installation. [socksdeck-com]

* Wiregaurd dl signture. [socksdeck-com]

* Xray arm sha1. [socksdeck-com]

* Permission issues. [socksdeck-com]

* Ssh libery bug. [socksdeck-com]

* Ssh liberty plus. [socksdeck-com]

* Bug. [socksdeck-com]

* Issues and permissions. [socksdeck-com]

* Key. [socksdeck-com]

### Other

* Update. [socksdeck-com]

* Set installed version for all packages. [socksdeck-com]

* Only set installed version if instation success. [socksdeck-com]

* Fix. [socksdeck-com]

* Merge branch 'main' of github.com:socksdeck/SocksDeck-Manager. [socksdeck-com]

* Merge pull request #4603 from kursataktas/socksdeck-manager-guru. [SocksDeck]

  Introducing SocksDeck-Manager Guru on Gurubase.io

* Fix guru badge. [Kursat Aktas]

* Introducing SocksDeck-Manager Guru on Gurubase.io. [Kursat Aktas]

* Speed up installation process. [socksdeck-com]

* Update. [socksdeck-com]

* Update to latest version of nginx. [socksdeck-com]

* Refactor package manager, add .lock to a specific version. [socksdeck-com]

* Bump panel. [socksdeck-com]

* Revert python to 3.10. [socksdeck-com]

* Rename splithttp to xhttp. [socksdeck-com]

* Reduce the docker size. [socksdeck-com]

* Add port range for supporting other protocols. [socksdeck-com]

* Update. [socksdeck-com]

* Exclude arm build in dev. [socksdeck-com]

* Update dependecy. [socksdeck-com]

* Update. [socksdeck-com]

* Start background tasks. [socksdeck-com]

* Improve docker. [socksdeck-com]

* Bring mariadb to the local folder. [socksdeck-com]

* Sepeate panel installation and run. [socksdeck-com]

* Update to xray 24.11.11. [socksdeck-com]

* Change to xhttp. [socksdeck-com]

* Better prop. [socksdeck-com]

* Update README.md. [SocksDeck]

* Change permission of all data to 600. [socksdeck-com]

* Use https download link. [socksdeck-com]

* Check hash during download for more security. [socksdeck-com]

* Update CONTRIBUTING.md. [lymanjre]

* Update CONTRIBUTING.md. [lymanjre]

* Update CONTRIBUTING.md. [SocksDeck]

* Update README.md. [SocksDeck]


## v10.70.5 (2024-08-15)

### New

* Add custom version installer UI. [socksdeck-com]

### Fix

* Custom version installer. [socksdeck-com]

### Other

* Use pypi for version dialog. [socksdeck-com]


## v10.70.1 (2024-07-30)

### Fix

* Changing default os python version. [socksdeck-com]

* Haproxy installation bug. [socksdeck-com]

### Other

* Use: domain socket instead of port in splithttp. [socksdeck-com]


## v10.70.0 (2024-07-29)

### New

* Add custom url test. [socksdeck-com]

* Add quic support for splithttp and panel. [socksdeck-com]

* Some optimization and add splithttp. [socksdeck-com]

### Fix

* Fakesni bugs. [socksdeck-com]

* Singbox bug. [socksdeck-com]

* Cert bugs. [socksdeck-com]

* Firewall for quic. [socksdeck-com]

* Haproxy ss bug. [socksdeck-com]

* Bug. [socksdeck-com]

* Ssh error bug. [socksdeck-com]

* Cert issue first install. [socksdeck-com]

* Bugs. [socksdeck-com]

* Split http bug. [socksdeck-com]

* Permission for sshd. [socksdeck-com]

* Version. [socksdeck-com]

* Tls bug in fake domain. [socksdeck-com]

* Bug. [socksdeck-com]

### Other

* Show all domain configs in cli. [socksdeck-com]

* Merge branch 'haproxyv3' [socksdeck-com]

* Update haproxy to v3. [socksdeck-com]

* Add splithttp h2 to nginx. [socksdeck-com]

* Revert using map. [socksdeck-com]

* Change to map for extra performance. [socksdeck-com]

* Update app.cfg. [SocksDeck]

* Remove cdn from getting cert. [socksdeck-com]

* Merge pull request #4287 from SATORU-FUJINUMA/main. [SocksDeck]

  Add automated support for LXC containers

* Create README.fa.md. [Satoru]

* Update README.md. [Satoru]

* README.md for LXC containers. [Satoru]

* Add utils to bind container ports automatically. [SATORU-FUJINUMA]

* Fix fedora LXD installation. [SATORU-FUJINUMA]

* Add scripts to bind ports from LXC. [SATORU-FUJINUMA]

* Fix echo bug. [SATORU-FUJINUMA]

* Print admin links and TUI information. [SATORU-FUJINUMA]

* Add printing admin links. [SATORU-FUJINUMA]

* Make alma/rocky suport. [SATORU-FUJINUMA]

* Rename operation dir. [SATORU-FUJINUMA]

* Be verbose about OS detection. [Satoru]

* Add LXD setup file. [SATORU-FUJINUMA]


## v10.50.4 (2024-07-17)

### Fix

* Small bugs. [socksdeck-com]


## v10.50.3 (2024-07-14)

### Fix

* Installation but. [socksdeck-com]


## v10.50.2 (2024-07-14)

### Fix

* Panel version. [socksdeck-com]

### Other

* Update LICENSE to GPLv3. [SocksDeck]

* Update README.md. [SocksDeck]

* Merge pull request #4238 from mmmray/patch-1. [SocksDeck]

  Update README.md

* Update README.md. [mmmray]

  https://github.com/XTLS/Xray-core/pull/2459#issuecomment-2079547682


## v10.50.1 (2024-07-14)

### Fix

* Sing routing. [socksdeck-com]


## v10.50.0 (2024-07-14)

### Fix

* Bug. [socksdeck-com]

* Diasplay bug. [socksdeck-com]

* Ipv6 cert. [socksdeck-com]

* Bug. [socksdeck-com]

* Ssh password auth warning bug. [socksdeck-com]

* Singbox routing issue. [socksdeck-com]

* Custom version installer. [socksdeck-com]

* Custom version installer. [socksdeck-com]

* Wireguard enable/disable users. [socksdeck-com]

### Other

* Force installation in venv. [socksdeck-com]

* Allow host to be empty. [socksdeck-com]

* Make reality and vless independently enable or disable. [socksdeck-com]

* Hidding configs. [socksdeck-com]

* More optimization in api communication. [socksdeck-com]


## v10.30.6 (2024-07-06)

### Fix

* Shadowsocks firewall. [socksdeck-com]

### Other

* Remove old domains from crts. [socksdeck-com]


## v10.30.5 (2024-07-03)

### Other

* Chg socksdeck-panel user shell to bash. [socksdeck-com]


## v10.30.4 (2024-07-02)

### Fix

* Bug. [socksdeck-com]


## v10.30.3 (2024-07-02)

### Fix

* Update usage bug. [socksdeck-com]


## v10.30.2 (2024-07-02)

### Fix

* Bug. [socksdeck-com]


## v10.30.1 (2024-07-02)

### Fix

* Permission issue. [socksdeck-com]

* Installer venv. [socksdeck-com]

### Other

* Fix. [socksdeck-com]

* Fix venv. [socksdeck-com]


## v10.30.0 (2024-07-02)

### Changes

* Just renaming ss-faketls.service to socksdeck-ss-faketls.service. [Sarina]

* Remove develop version installation option from menu.sh. [Sarina]

* Beta is venv compatible. [Sarina]

* Better ui. [Sarina]

* Run remove deprecated things bash script. [Sarina]

* Fix bug & refactor code & less logs. [Sarina]

* Refactor. [Sarina]

### Fix

* Wrong mode. [I'm Sarina Esmailzadeh Too]

* Bug related to socksdeck-cli.service the socksdeck-cli arguments were changed by the programmer but not announced. [Sarina]

* Fix: hide wg-quick@warp.service (warp) status ,when it's not enabled. [Sarina]

* Warp bug. [Sarina]

* Warp incorrect mode. [Sarina]

* Bug. [Sarina]

* Bug. [Sarina]

* Venv in installer script. [Sarina]

* Bugs. [Sarina]

* Loop. [socksdeck-com]

* Update. [socksdeck-com]

* Bugs. [Sarina]

* Run command with 'su socksdeck-panel' in virtual env. [Sarina]

* SocksDeck-panel service venv bug. [Sarina]

* Build socksdeckpanel package from source in debug mode. [Sarina]

* Parsing jinja files  bug. [Sarina]

* Jinja parsing bug. [Sarina]

* Haproxy install check. [Sarina]

### Other

* Update. [socksdeck-com]

* Update. [socksdeck-com]

* Merge branch 'main' of github.com:socksdeck/SocksDeck-Manager. [socksdeck-com]

* Update app.cfg. [SocksDeck]

* Update app.cfg. [SocksDeck]

* Better panel management. [socksdeck-com]

* Better purge. [socksdeck-com]

* Better logging. [socksdeck-com]

* Do not delete resolveconf. [socksdeck-com]

* Only set custom dns config if dns is not working. [socksdeck-com]

* Update xray to 1.8.16. [socksdeck-com]

* Remove delay in restarting service. [socksdeck-com]

* Fix first installation progress windows. [socksdeck-com]

* Merge pull request #4190 from Iam54r1n4/devm10-patch-9. [SocksDeck]

  Renaming ss-faketls.service to socksdeck-ss-faketls.service

* Update disable.sh. [SocksDeck]

* Update install.sh. [SocksDeck]

* Merge pull request #4175 from Iam54r1n4/devm10-patch7. [SocksDeck]

  Fix socksdeck-cli service bug

* Merge pull request #4179 from Iam54r1n4/devm10-patch-8. [SocksDeck]

  Fix warp incorrect mode

* Merge pull request #4197 from Iam54r1n4/devm10-patch-10. [SocksDeck]

  Remove develop version installation option from menu.sh

* Merge pull request #4202 from Iam54r1n4/patch-1. [SocksDeck]

  Update CONTRIBUTING.md

* Update CONTRIBUTING.md. [I'm Sarina Esmailzadeh Too]

  This Contribution Guide must be completed. We need people to contribute.

* Merge pull request #4078 from Iam54r1n4/devm10-patch-6. [SocksDeck]

  Fix venv in installer script

* Del: installer utils e.g. remove installer isolated utils. [Sarina]

* Del: unwanted change. [Sarina]

* Merge pull request #4098 from Iam54r1n4/devm10-patch-7. [SocksDeck]

  Bug fixes

* Merge pull request #4077 from Iam54r1n4/devm10-patch-5. [SocksDeck]

  del: useless bash scripts

* Del: useless bash scripts. [Sarina]

* Update. [socksdeck-com]

* Update. [socksdeck-com]

* Merge pull request #4012 from Iam54r1n4/devm10-patch-4. [SocksDeck]

  Add python virtual environment

* Add: python virtual env. [Sarina]

* Update README.md. [SocksDeck]

* Update cloud-init.yml. [lymanjre]


## v10.20.4 (2024-04-13)

### Fix

* Auto update bug. [socksdeck-com]


## v10.20.2 (2024-04-12)

### Changes

* Code refactor. [Sarina]

### Fix

* Singbox grpc configs bug. [Sarina]

### Other

* Merge pull request #3971 from Iam54r1n4/devm10-patch-2. [SocksDeck]

  Fix singbox grpc configs bug

* Update. [socksdeck-com]


## v10.20.1 (2024-04-12)

### Fix

* Installation bug. [socksdeck-com]

### Other

* Disable stoping services. [socksdeck-com]


## v10.20.0 (2024-04-12)

### New

* Add exact status. [socksdeck-com]

### Fix

* Don't set warp sites when warp isn't enable. [Sarina]

* Warp in custom(domestic) sites mode(xray) [Sarina]

* Bug. [socksdeck-com]

* Upgrading issue? [socksdeck-com]

* Icmp bug. [socksdeck-com]

* Icmp v6 bug. [socksdeck-com]

* Bug. [socksdeck-com]

* Some warp issues. [socksdeck-com]

* Bug. [socksdeck-com]

* Error if core is not xray. [socksdeck-com]

* Dispatcher configs. [Sarina]

* Shadowsocks config condition. [Sarina]

### Other

* Merge pull request #3964 from Iam54r1n4/devm10-patch-1. [SocksDeck]

  Fix warp in custom(domestic) sites mode (xray)

* ? [socksdeck-com]

* Disable manual config import. [socksdeck-com]

* Restart mariadb to fix upgrading issue. [socksdeck-com]

* Add delay for restarting cli. [socksdeck-com]

* Disable panel services before updating. [socksdeck-com]

* Refactor. [socksdeck-com]

* Show exact service status. [socksdeck-com]

* Fix. [socksdeck-com]

* Update haproxy ot 2.9.7. [socksdeck-com]

* Update. [socksdeck-com]

* Update. [socksdeck-com]

* Update. [socksdeck-com]

* Re;ove 3.13. [socksdeck-com]

* Update python3.13. [socksdeck-com]

* Merge branch 'main' of github.com:socksdeck/SocksDeck-Manager. [socksdeck-com]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_cn.md. [lymanjre]

* Update README_cn.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Remove blinker. [socksdeck-com]

* Update xray. [socksdeck-com]

* Update pip. [socksdeck-com]

* Update cli progrss. [socksdeck-com]

* Fewer logs. [socksdeck-com]

* Merge pull request #3908 from er888kh/main. [SocksDeck]

  Fix various logging policies

* Explicitly set nginx error log level. [Erfan Khadem]

* Fix Xray logging policy. [Erfan Khadem]

  If `access` or `output` paths are omitted, the program sends them
  through `stdout`, which intern gets writter to the systemd journal.

* Fix default logging level. [Erfan Khadem]

* Enable OOM Killing of Xray. [Erfan Khadem]

* Merge pull request #3927 from Iam54r1n4/devm-disable-config. [SocksDeck]

  Disable unwanted configs

* Add: disable configs when not needed (xray) [Sarina]

* Add: disable configs when not needed (singbox) [Sarina]

* Update README_ru.md. [lymanjre]

* Update README_cn.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]


## v10.14.0 (2024-03-25)

### Fix

* Cli. [socksdeck-com]

* Mysql stop. [socksdeck-com]

* Typo. [socksdeck-com]

### Other

* Start mariadb if not started. [socksdeck-com]

* Fix socksdeck-cli. [socksdeck-com]

* Merge pull request #3872 from cr4zyfish/patch-2. [SocksDeck]

  Update socksdeck_installer.sh

* Update socksdeck_installer.sh. [cr4zyfish]

  Check OS before install (in addition to root check).


## v10.12.1 (2024-03-20)

### Other

* Merge pull request #3864 from cr4zyfish/patch-1. [SocksDeck]

  Update download_install.sh

* Update download_install.sh. [cr4zyfish]

  Check OS before install


## v10.12.0 (2024-03-19)

### Changes

* Disable/enable xray dynamically. [Sarina]

* Improve. [Sarina]

* Refactor. [Sarina]

* Export hpanel essential fields by bash itself. [Sarina]

* Using current.json instead of query from db. [Sarina]

* Use environment and handle enabling/disabling services. [Sarina]

### Fix

* Ipv4 tcp kernel parameter bug. [Sarina]

### Other

* Merge pull request #3836 from Iam54r1n4/dev-patch38. [SocksDeck]

  Fix disabling unwanted services in apply/install

* Refactor. [SocksDeck]

* Add: read/write permission to .env file only for root. [Sarina]

* Add: install/apply environment generator. [Sarina]

* Merge pull request #3834 from Iam54r1n4/dev-patch37. [SocksDeck]

  Fix ipv4 tcp kernel parameter bug

* Update socksdeck cli. [socksdeck-com]


## v10.11.1 (2024-03-16)

### Other

* Remove test and deprecated gost. [socksdeck-com]


## v10.11.0 (2024-03-15)

### Changes

* Generate .env file in run.sh. [Sarina]

* Src to last commit. [Sarina]

* Refactor (add env file to service) [Sarina]

* More reasonable name. [Sarina]

* Make socksdeck-cli a service. [Sarina]

### Fix

* Xray issue. [socksdeck-com]

* SocksDeck-cli nginx location. [Sarina]

* Typo. [Sarina]

### Other

* Disable logging to file. [socksdeck-com]

* Merge pull request #3806 from Iam54r1n4/dev-patch35. [SocksDeck]

  Refactor socksdeck-cli

* Del: unused code. [Sarina]

* Merge pull request #3805 from Iam54r1n4/dev-patch35. [SocksDeck]

  add socksdeck cli

* Del: unused command. [Sarina]

* Del: unused things. [Sarina]

* Merge branch 'main' into dev-patch35. [Sarina]

* Del: test comment. [Sarina]

* Add: redirection. [Sarina]

* Add: config file. [Sarina]

* Chg. [Sarina]

* Add: socksdeck-next-core(SocksDeck Cli) [Sarina]


## v10.10.20 (2024-03-11)

### New

* Add http upgrade in xray. [socksdeck-com]

### Other

* Upgrade to xray 1.8.9. [socksdeck-com]

* Upgrade to singbox 1.8.8. [socksdeck-com]

* Merge pull request #3781 from Iam54r1n4/patch-1. [SocksDeck]

  Update status.sh

* Update status.sh. [I'm Sarina Esmailzadeh Too]


## v10.10.18 (2024-03-10)

### Changes

* Restart.sh. [Sarina]

* Warp status.sh. [Sarina]

* Restart.sh & status.sh  output. [Sarina]

* Restart.sh output. [Sarina]

* Status output format. [Sarina]

### Fix

* Restart script. [Sarina]

* Python install. [socksdeck-com]

### Other

* Merge pull request #3779 from Iam54r1n4/dev-patch29. [SocksDeck]

  Change restart.sh output

* Update restart.sh. [SocksDeck]

* Merge pull request #3776 from Iam54r1n4/dev-patch29. [SocksDeck]

  Change in restart.sh & status.sh

* Add: more services to restart script. [Sarina]

* Add: telegram service to status script. [Sarina]


## v10.10.16 (2024-03-07)

### Fix

* Bug. [socksdeck-com]


## v10.10.15 (2024-03-07)

### Fix

* Saving ipv6. [socksdeck-com]

* Domain longer than 64 chars. [socksdeck-com]

* Cert for long domains. [socksdeck-com]

* Wireguard behind firewall. [socksdeck-com]

* Self signed cert of long domains. [socksdeck-com]

### Other

* Update firewall. [socksdeck-com]


## v10.10.14 (2024-03-07)

### Fix

* Set setting. [socksdeck-com]

* Install of version 8. [socksdeck-com]

### Other

* Fix zope not installed. [socksdeck-com]

* Set default locale. [socksdeck-com]

* Fix; disable auto update. [socksdeck-com]


## v10.10.12 (2024-03-07)

### Fix

* Update from panel. [socksdeck-com]

* Ssh lib link. [socksdeck-com]

* Installer. [socksdeck-com]


## v10.10.11 (2024-03-07)

### Fix

* Release can not be installed. [socksdeck-com]

* Release. [socksdeck-com]


## v10.10.10 (2024-03-07)

### New

* Add custom version installation. [socksdeck-com]

* Add more security for first login. [socksdeck-com]

* Add faketls. [socksdeck-com]

* Add shadowsocks 2022. [socksdeck-com]

* Add http upgrade transport. [socksdeck-com]

* Add faketls mode. [socksdeck-com]

* Add shadowsocks 2022 version. [socksdeck-com]

* Add hex and base64encode to jinja. [socksdeck-com]

* Force ipv4 if ipv4 enabled. [socksdeck-com]

* Optimize memory usage and with more request. [socksdeck]

* Add initial child support. [socksdeck]

* Add wireguard. [socksdeck]

* Add ansi handler. [socksdeck]

* Add version to the title. [socksdeck]

* Progressbar. [socksdeck]

* Add progress_bar. [socksdeck]

* Add qr code after update. [socksdeck]

* Add upgrade linux packages message. [socksdeck]

* Add last version of release and beta in make. [socksdeck]

* Add upgrade to download. [socksdeck]

* Update from remote. [socksdeck]

* Add qr code. [socksdeck]

* Add adobe to warp list. [socksdeck]

* Support for warp custom sites. [socksdeck]

* Show warning in case of password authentication. [socksdeck]

* Add vscode path. [socksdeck]

* Add debug to makefile. [socksdeck]

* Add socksdeck-panel source. [socksdeck]

* Add grpc reality singbox. [socksdeck]

* Add tuic and hysteria to jinja. [socksdeck]

* Add jinja parser. [socksdeck]

* Add jinja parser. [socksdeck]

* Change python version to 3.11. [socksdeck]

* Convert api to jinja. [socksdeck]

* Add alternative certificate if is fake domain. [socksdeck]

* Add rules in firewall for tuic and hysteria. [socksdeck]

* Add hystriav2 and tuic. [socksdeck]

### Changes

* Refactor. [Sarina]

* Better doc. [Sarina]

* Refactor. [Sarina]

* Better name. [Sarina]

* Include singbox_multiplex jinja file instead of duplicate same code in every config. [Sarina]

* Remove temporary access. [socksdeck]

* Root user to socksdeck-panel user for running update-usage (in crontab) [Sarina]

* Is_valid_input. [Sarina]

* Better naming. [socksdeck]

* Restructure reality hysteria2 tuic port management. [socksdeck]

### Fix

* Nginx 403 response (upload backup) [Sarina]

* B ug. [socksdeck-com]

* Bug. [socksdeck-com]

* Bug. [socksdeck-com]

* No commit message. [socksdeck-com]

* No commit message. [socksdeck-com]

* Bug. [socksdeck-com]

* Installing mysqlclient==2.2.1 with pip(upgrade pip) [Sarina]

* Ipv6 issue in tuic and hysteria. [socksdeck-com]

* Refactor. [Sarina]

* Bug. [Sarina]

* Doh (google dns) tested, worked on GET|POST method. [Sarina]

* Faketls bug. [socksdeck-com]

* Update bug. [socksdeck-com]

* Doh. [Sarina]

* Tgo jinja. [socksdeck-com]

* Erlang. [Sarina]

* Erlang mtproto proxy. [Sarina]

* Tgo telegram mtproto library. [Sarina]

* Mtprotoproxy library. [Sarina]

* Haproxy install bug. [socksdeck-com]

* Bug in wireguard. [socksdeck-com]

* Bug. [socksdeck-com]

* Bug in view link. [socksdeck-com]

* Bug. [root]

* Jinja.py. [Sarina]

* Bug in rendering configs. [Sarina]

* Netplan dir bug. [Sarina]

* Wireguard bug. [Sarina]

* Bug. [socksdeck]

* Installation bug, [socksdeck]

* Change ip bug. [socksdeck]

* Install bug. [socksdeck]

* Update bug. [socksdeck]

* Update. [socksdeck]

* Installer bug. [socksdeck]

* Bug. [socksdeck]

* Static files. [socksdeck]

* Apply. [socksdeck]

* Bug. [socksdeck]

* Bug. [socksdeck]

* Typo. [socksdeck]

* Warning. [socksdeck]

* Installed panel version. [socksdeck]

* Issue  in update and install. [socksdeck]

* Bug. [socksdeck]

* Bug in wiregaurd. [socksdeck]

* Progressbar. [socksdeck]

* Progressbar. [socksdeck]

* Bug for not exiting from new processbar. [socksdeck]

* Warp_plus_code. [socksdeck]

* Bug in pre-release version. [socksdeck]

* Update bug. [socksdeck]

* Hysteria2 server side config. [Sarina]

* Exit progress bar when it finishs. [socksdeck]

* Bug in release. [socksdeck]

* Make hysteria server side config dynamically from DB. [Sarina]

* Update usage bug. [socksdeck]

* Update usage bug. [socksdeck]

* Beta. [socksdeck]

* Bug in lastversion. [socksdeck]

* Bug. [socksdeck]

* Bug. [socksdeck]

* Update bug. [socksdeck]

* Firewall. [socksdeck]

* Cert bug. [socksdeck]

* Acme.sh bug. [socksdeck]

* Cert issue. [socksdeck]

* Bug. [socksdeck]

* Bug. [socksdeck]

* Bug. [socksdeck]

* Bug. [socksdeck]

* Not finished message for updating. [socksdeck]

* Version bug. [socksdeck]

* Acme.sh. [socksdeck]

* Cert of long and restricted domains. [socksdeck]

* Update usage bug. [socksdeck]

* Fix: @ [socksdeck]

* Bug. [socksdeck]

* Paths. [socksdeck]

* Common.conf.j2. [Sarina]

* Is_domain_valid regex. [Sarina]

* Using commander.py update-usage instead of using update_usage.sh script directly. [Sarina]

* Validators. [Sarina]

* Bug. [Sarina]

* Firewall udp bug. [socksdeck]

* Bug. [socksdeck]

* Firewall bug. [socksdeck]

* Dns server. [socksdeck]

* Bug. [socksdeck]

* Downgrade. [socksdeck]

* Update issue. [socksdeck]

* Replacement of dns with systemd. [socksdeck]

* Cert bug. [socksdeck]

* Bug. [socksdeck]

* Bug in cert. [socksdeck]

* Haproxy issues for ssl cert. [socksdeck]

* Firewall issues. [socksdeck]

* Haproxy first use. [socksdeck]

* Panel link issue. [socksdeck]

* Bug in panel links. [socksdeck]

* Check. [socksdeck]

* Typo. [socksdeck]

* First link bug. [socksdeck]

* Bugs. [socksdeck]

* Better display. [socksdeck]

* Dns issue. [socksdeck]

* Download location. [socksdeck]

* Missing. [socksdeck]

* Notifs. [socksdeck]

* Directory. [socksdeck]

* Bug. [socksdeck]

* Beta version issue. [socksdeck]

* Bug. [socksdeck]

* Firewall. [socksdeck]

* Question on upgrade. [socksdeck]

* Remove remote access. [socksdeck]

* Bug. [socksdeck]

* Singbox install issue. [socksdeck]

* Password auth notifi issue. [socksdeck]

* Warp_sites bug. [socksdeck]

* Not showing global ip. [socksdeck]

* Add support for fake domains. [socksdeck]

* Singbox installation bug. [socksdeck]

* Issues bug. [socksdeck]

* First release bug. [socksdeck]

* Getting cert. [socksdeck]

* Issues. [socksdeck]

* Bug. [socksdeck]

* Certificate issue. [socksdeck]

* Cfg path. [socksdeck]

* Naming. [socksdeck]

* Jinja issue. [socksdeck]

* Bug. [socksdeck]

* Make file. [socksdeck]

* Bug. [socksdeck]

* Bug in static files. [socksdeck]

* Typo. [socksdeck]

* Exit code. [socksdeck]

* No-gui. [socksdeck]

* Mtproxy. [socksdeck]

* Bug in vscode launch. [socksdeck]

* Path issue. [socksdeck]

* Path issue. [socksdeck]

* Comment(remove) replacement ssh_server_port in bash. [Sarina]

* Using jinja "exec" function instead of specific functions. [Sarina]

* TEMP_LINK_VALID_TIME variable in def-link.conf.j2. [Sarina]

* Common/jinja.py encoding bug. [Sarina]

* Prerelease. [socksdeck]

* Naming bug. [socksdeck]

* Bug. [socksdeck]

* Trojan grpc. [socksdeck]

* Bug. [socksdeck]

* Haproxy bug. [socksdeck]

* Haproxy issue. [socksdeck]

* Forward. [socksdeck]

* Bug. [socksdeck]

* Routing. [socksdeck]

* Xray multi inbounds. [socksdeck]

* Reality jinja. [socksdeck]

* Bug. [socksdeck]

* Ssl. [socksdeck]

* Bugs. [socksdeck]

* Progress. [socksdeck]

* Vless bug. [socksdeck]

* Ssl certs. [socksdeck]

* Back button. [socksdeck]

* H2_vless_grpc_new.json.j2 typo (xray) [Sarina]

* Missed serviceName (xray) [Sarina]

* Missed path h2_ss_grpc_new.json.j2 (xray) [Sarina]

* Typo in dns.json.j2. [Sarina]

* Comment with "//" instead of "#" [Sarina]

* Missed path. [Sarina]

* 02_dns.json.j2 typo (xray) [Sarina]

* 02_dns.json.j2 typo. [Sarina]

* Vless_grpc_new.json.template. [Sarina]

* Common/jinja.py bug. [Sarina]

* Bug(typo) (often occurred in jinja loops) [Sarina]

* Haproxy bug. [socksdeck]

* Xray won't restart after a problem. [socksdeck]

* Not installed pymysql. [socksdeck]

* Tpyo. [socksdeck]

* Hysteria password. [socksdeck]

* Bug. [socksdeck]

* Missing dependencies. [socksdeck]

* Bug. [socksdeck]

* Quit. [socksdeck]

* Firewall bugs. [socksdeck]

* Install old version. [socksdeck]

* Bug. [socksdeck]

* Bug in update release version. [socksdeck]

* Version. [socksdeck]

* Downgrade. [socksdeck]

* Ansii issue. [socksdeck]

* Bug. [socksdeck]

* Db. [socksdeck]

* Install mysql. [socksdeck]

* Bug. [socksdeck]

* Remove remote. [socksdeck]

### Other

* Merge branch 'main' of github.com:socksdeck/SocksDeck-Manager. [socksdeck-com]

* Merge pull request #3720 from Iam54r1n4/dev-patch25. [SocksDeck]

  Fix nginx 403 response (upload backup)

* Set package mode after installation. [socksdeck-com]

* Disable download youtube. [socksdeck-com]

* Fix. [socksdeck-com]

* Update. [socksdeck-com]

* Add version to paramers. [socksdeck-com]

* New add version var. [socksdeck-com]

* Depracted old release method. [socksdeck-com]

* Update README.md. [SocksDeck]

* Update displaying install situation. [socksdeck-com]

* Add more secutiry. [socksdeck-com]

* Merge pull request #3642 from miladtavakoli/main. [SocksDeck]

  Add ookla-speedtest  Warp

* Update 03_routing.json.j2. [Milad Tavakoli]

  Add "ookla-speedtest" to warp outbound

* Add jq to the installation. [socksdeck-com]

* Merge pull request #3630 from Iam54r1n4/fix-pip. [SocksDeck]

  Fix installing mysqlclient==2.2.1 with pip(upgrade pip)

* Make apply config quicker. [socksdeck-com]

* Merge pull request #3618 from Iam54r1n4/wg-usage-command. [SocksDeck]

  add: wireguard update usage command

* Add: wireguard update usage command. [Sarina]

* Merge pull request #3616 from Iam54r1n4/fix-doh2. [SocksDeck]

  fix: doh (google dns)

* Merge branch 'main' of github.com:socksdeck/SocksDeck-Manager. [socksdeck-com]

* Merge pull request #3613 from Iam54r1n4/fix-doh. [SocksDeck]

  Fix doh

* Update common.conf.j2. [SocksDeck]

* Remove depracted options. [socksdeck-com]

* Remove old shadowtls and use singbox shadowtls. [socksdeck-com]

* Reload haproxy after getting certs. [socksdeck-com]

* Use let's encrypt first and zerossl as fallback. [socksdeck-com]

* Remove old files before applying variables. [socksdeck-com]

* Speedup installing multiple packages. [socksdeck-com]

* Merge pull request #3611 from Iam54r1n4/fix-mtproxy. [SocksDeck]

  fix: erlang

* Remove unneccasry check. [socksdeck]

* Merge pull request #3583 from Iam54r1n4/fix-mtproxy. [SocksDeck]

  fix: mtprotoproxy library

* Update mtg.toml.j2. [SocksDeck]

* Del: telegram secret fn. [Sarina]

* Del: to_hex. [Sarina]

* Merge branch 'main' into fix-mtproxy. [I'm Sarina Esmailzadeh Too]

* Fix bugs. [socksdeck-com]

* Update req. [socksdeck]

* Merge branch 'main' of github.com:socksdeck/SocksDeck-Server. [socksdeck]

* Merge pull request #3548 from Iam54r1n4/singbox-mux. [SocksDeck]

  Add mux object to singbox server side config

* Refactor: multiplex config rendering. [Sarina]

* Merge branch 'singbox-mux' of github.com:Iam54r1n4/SocksDeck-Server into singbox-mux. [Sarina]

* Add: singbox multiplex jinja file. [Sarina]

* Merge branch 'singbox-mux' of github.com:Iam54r1n4/SocksDeck-Server into HEAD. [Sarina]

* Add: multiplex object to singbox configs. [Sarina]

* Merge pull request #3555 from Iam54r1n4/bug-fix. [SocksDeck]

  Fix netplan dir bug

* Merge pull request #3569 from Iam54r1n4/fix-wireguard. [SocksDeck]

  Fix wireguard typo

* Force link in ansi. [socksdeck]

* Force https. [socksdeck]

* Remove flask_babelex. [socksdeck]

* Speed up restarting panel. [socksdeck]

* Better verify warp. [socksdeck]

* Disable anssi modes after setup. [socksdeck]

* Restart haproxy and nginx on install. [socksdeck]

* Simpler install. [socksdeck]

* Update installer. [socksdeck]

* Force release via old script. [socksdeck]

* Possible fix. [socksdeck]

* Update. [socksdeck]

* Update cli_progress. [socksdeck]

* Update. [socksdeck]

* Better logs. [socksdeck]

* Update. [socksdeck]

* Update. [socksdeck]

* Update. [socksdeck]

* Better log in update. [socksdeck]

* Make unzip quite. [socksdeck]

* Update cli_progress. [socksdeck]

* Silent get. [socksdeck]

* Update log. [socksdeck]

* Update progress. [socksdeck]

* Better handle install logs. [socksdeck]

* Fewer logs. [socksdeck]

* Add subtitle. [socksdeck]

* Add Title. [socksdeck]

* Update: progress and installation. [socksdeck]

* Merge branch 'main' of github.com:socksdeck/SocksDeck-Server. [socksdeck]

* Merge pull request #3523 from Iam54r1n4/hysteria2. [SocksDeck]

* Update. [socksdeck]

* Merge pull request #3519 from Iam54r1n4/hysteria2. [SocksDeck]

  Make hysteria server side config dynamically from DB

* Better version management. [socksdeck]

* Improve acme.sh. [socksdeck]

* Optimizing cert. [socksdeck]

* Update. [socksdeck]

* Speedup acme.sh. [socksdeck]

* Install xray to subfolder. [socksdeck]

* Update xray to 1.8.7 and singbox to 1.7.8. [socksdeck]

* Update. [socksdeck]

* Better manage panel link. [socksdeck]

* Merge pull request #3489 from Iam54r1n4/main. [SocksDeck]

  fix: common.conf.j2

* Merge pull request #3457 from YaoSiQian/main. [SocksDeck]

  Update README_cn.md

* Update README_cn.md. [YaoSiQian]

* Merge pull request #3488 from Iam54r1n4/main. [SocksDeck]

  add: new proxy path to nginx

* Update common.conf.j2. [SocksDeck]

* Add: new proxy path to nginx. [Sarina]

* Update README_ru.md. [lymanjre]

* Update README_cn.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_cn.md. [lymanjre]

* Update README_ru.md. [lymanjre]

* Update README_cn.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_ru.md. [lymanjre]

* Update README_ru.md. [lymanjre]

* Update README_cn.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Merge pull request #3449 from Iam54r1n4/commander. [SocksDeck]

  Adding socksdeck-manager/common/commander.py

* Merge branch 'socksdeck:main' into commander. [I'm Sarina Esmailzadeh Too]

* Update README.md. [lymanjre]

* Update LICENSE.md. [lymanjre]

* Rename LICENSE to LICENSE.md. [lymanjre]

* Update LICENSE. [lymanjre]

* Update LICENSE. [lymanjre]

* Update LICENSE. [lymanjre]

* Refactor: using assert instead of raise. [Sarina]

* Refactor: commander.py. [Sarina]

* Add: unit test for commander validators. [Sarina]

* Add: apply-users command (quick apply) & "--no-gui" flag. [Sarina]

* Add: command.py to sudoers. [Sarina]

* Add: shebang to scripts. [Sarina]

* Add: get-cert and update-usage commands. [Sarina]

* Del: is_valid_string function. [Sarina]

* Add: executable flag to commander.py. [Sarina]

* Refactor. [Sarina]

* Add: temporary-access command to commander.py. [Sarina]

* Add: shebang to commander.py. [Sarina]

* Merge branch 'socksdeck:main' into commander. [I'm Sarina Esmailzadeh Too]

* Merge pull request #3436 from Hiiirad/patch-2. [SocksDeck]

  Update install.sh

* Update install.sh. [Hirad Rasoolinejad]

  Alphabetically ordered and removed duplicate packages

* Update menu.sh. [lymanjre]

* Update menu.sh. [lymanjre]

* Even more refactor. [Sarina]

* Refactor and sanitized input and implement run commnad. [Sarina]

* Add: prototype of commander.py. [Sarina]

* Update README_cn.md. [lymanjre]

* Update README_ru.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update. [socksdeck]

* Update README.md. [lymanjre]

* Merge pull request #3432 from alirezarm78/main. [SocksDeck]

  Fix conflicts between resolvconf and systemd-resolved

* Fix conflicts between resolvconf and systemd-resolved. [Alireza Rahmani]

* Merge pull request #3428 from Hiiirad/patch-1. [SocksDeck]

  Reformatted and lint jinja.py

* Reformatted and lint jinja.py. [Hirad Rasoolinejad]

* Update README_cn.md. [lymanjre]

* Update README_ru.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_ru.md. [lymanjre]

* Update README_cn.md. [lymanjre]

* Update README_ru.md. [lymanjre]

* Update README_cn.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Merge pull request #3410 from leic4u/patch-3. [lymanjre]

  Update README.md

* Update README.md. [leic4u]

  fix some mistake

* Merge pull request #3409 from leic4u/patch-2. [lymanjre]

  Update README_cn.md

* Update README_cn.md. [leic4u]

  improve localized chinese language
  /en 改进本地化的中文翻译

* Update change_ip.sh. [lymanjre]

  Change directory to the location of WARP files

* Update change_ip.sh. [lymanjre]

  Change directory to the location of WARP files

* Update README_cn.md. [lymanjre]

* Update README_ru.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_ru.md. [lymanjre]

* Update README_cn.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* When zerotls fail retry from letsencrypt. [socksdeck]

* Better manage of upgrade. [socksdeck]

* Add lock. [socksdeck]

* Merge pull request #3354 from sigseg5/main. [SocksDeck]

  Update translation in README_ru.md file

* Update translation in README_ru.md file. [sigseg5]

* Disable linux upgrade. [socksdeck]

* Remove duplicate. [socksdeck]

* Better cert. [socksdeck]

* Better color. [socksdeck]

* Fix download. [socksdeck]

* Update download. [socksdeck]

* Add direct download of beta version. [socksdeck]

* Only zero ssl. [socksdeck]

* Better cert management. [socksdeck]

* Reload only. [socksdeck]

* Fix orders. [socksdeck]

* Speedup apply users. [socksdeck]

* Update speed. [socksdeck]

* Always register zerossl account. [socksdeck]

* Better Progress. [socksdeck]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Merge pull request #3335 from Iam54r1n4/ssh-warning. [SocksDeck]

  Ssh warning

* Merge branch 'socksdeck:main' into ssh-warning. [I'm Sarina Esmailzadeh Too]

* Feature: show warning if PasswordAuthentication is enable in ssh server. [Sarina]

* Merge pull request #3344 from leic4u/main. [SocksDeck]

  Update README_cn.md

* Update README_cn.md. [leic4u]

* Update. [socksdeck]

* Fix new install. [socksdeck]

* Update. [socksdeck]

* Remove old replace. [socksdeck]

* Reload haproxy after getting cert. [socksdeck]

* Update name. [socksdeck]

* Update panel to use socksdeck manager. [socksdeck]

* Change name to socksdeck-manager. [socksdeck]

* Add more options. [socksdeck]

* Update. [socksdeck]

* Add debugger. [socksdeck]

* Add auto reload to panel. [socksdeck]

* Remove redundent build. [socksdeck]

* Use app.cfg from deployed panel. [socksdeck]

* Update panel. [socksdeck]

* Update. [socksdeck]

* Add build and debug config for vscode. [socksdeck]

* Remove all old .template files. [socksdeck]

* Merge pull request #3325 from socksdeck/dependabot/submodules/socksdeck-panel/src-be4b12e. [SocksDeck]

  build(deps): bump socksdeck-panel/src from `b2b3cf4` to `be4b12e`

* Build(deps): bump socksdeck-panel/src from `b2b3cf4` to `be4b12e` [dependabot[bot]]

  Bumps [socksdeck-panel/src](https://github.com/socksdeck/SocksDeck-Panel) from `b2b3cf4` to `be4b12e`.
  - [Release notes](https://github.com/socksdeck/SocksDeck-Panel/releases)
  - [Commits](https://github.com/socksdeck/SocksDeck-Panel/compare/b2b3cf44d3c2fd309265d9b2e67ddd59f2566040...be4b12e4d18776796e9b1516582d66b2593dbfa6)

  ---
  updated-dependencies:
  - dependency-name: socksdeck-panel/src
    dependency-type: direct:production
  ...

* Merge pull request #3326 from leic4u/patch-1. [SocksDeck]

  Update README_cn.md

* Merge branch 'main' into patch-1. [SocksDeck]

* Merge pull request #3316 from Iam54r1n4/other-nginx-jinja. [SocksDeck]

  convert other and nginx templates to jinja files

* Merge branch 'socksdeck:main' into other-nginx-jinja. [I'm Sarina Esmailzadeh Too]

* Add: convert other/ templates to jinja files. [Sarina]

* Merge branch 'socksdeck:main' into nginx-jinja. [I'm Sarina Esmailzadeh Too]

* Add: convert nginx/parts templates to jinja files. [Sarina]

* Add: convert nginx/conf.d templates to jinja files. [Sarina]

* Delete docs/Russian_Flag.png. [lymanjre]

* Update README_cn.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_ru.md. [lymanjre]

* Update README_ru.md. [lymanjre]

* Update README_cn.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Create README_ru.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_cn.md. [lymanjre]

* Add Russian flag. [lymanjre]

* Update README_cn.md. [leic4u]

  Fix some unreasonable Chinese translations.

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Force python3.10 to be installed. [socksdeck]

* Remove old cfg files. [socksdeck]

* Remove all template files. [socksdeck]

* Convert haproxy, singbox and xray reality to jinja2. [socksdeck]

* Certs only for ssl domains. [socksdeck]

* Install only if needed. [socksdeck]

* Update jinja xray. [socksdeck]

* Update. [socksdeck]

* Fix pip. [socksdeck]

* Merge pull request #3285 from Iam54r1n4/singbox-xray-jinja. [SocksDeck]

  Using Jinja instead of Sed for making configs

* Merge branch 'socksdeck:main' into singbox-xray-jinja. [I'm Sarina Esmailzadeh Too]

* Update README.md. [lymanjre]

* Update python to 3.10. [socksdeck]

* This file had wrong name (had typo) [Sarina]

* Delete unwanted .template files. [Sarina]

* Modify: remove trailing comma and comments from json file after rendered with jinja (common/jinja.py) [Sarina]

* Modified: kcp_main.json.j2 (xray) [Sarina]

* Modified: http_main.json.j2 (xray) [Sarina]

* Add: tuic.json.j2 (incomplete jinja) [Sarina]

* Add: hysteria.json.j2 (incomplete jinja) [Sarina]

* Modified: better .j2 formatting (singbox) [Sarina]

* Add: xtls_main.json.j2 (xray) [Sarina]

* Add: quic_main.json.j2 (xray) [Sarina]

* Add: dispatcher_h2.json.j2 (xray) [Sarina]

* Add: dispatcher.json.j2 (xray) [Sarina]

* Add: ss4plugin.json.j2 (xray) [Sarina]

* Add: h2_vmess_ws_proxy.json.j2 (xray) [Sarina]

* Add: h2_vmess_ws_new.json.j2 (xray) [Sarina]

* Add: h2_vmess_proxy.json.j2 (xray) [Sarina]

* Add: h2_vmess_proxy.json.j2 (xray) [Sarina]

* Add: h2_vmess_grpc_proxy.json.j2 (xray) [Sarina]

* Add: h2_vmess_grpc_new.json.j2 (xray) [Sarina]

* Add: h2_vless_ws_proxy.json.j2 (xray) [Sarina]

* Add: h2_vless_ws_new.json.j2 (xray) [Sarina]

* Add: h2_vless_proxy.json.j2 (xray) [Sarina]

* Add: h2_vless_new.json.j2 (xray) [Sarina]

* Add: h2_vless_grpc_proxy.json.j2 (xray) [Sarina]

* Add: h2_vless_grpc_new.json.j2 (xray) [Sarina]

* Add: h2_trojan_ws_proxy.json.j2 (xray) [Sarina]

* Add: h2_trojan_ws_new.json.j2 (xray) [Sarina]

* Add: h2_trojan_proxy.json.j2 (xray) [Sarina]

* Add: h2_trojan_new.json.j2 (xray) [Sarina]

* Add: trojan_grpc_proxy.json.j2 (xray) [Sarina]

* Add: h2_trojan_grpc_new.json.j2 (xray) [Sarina]

* Add: h2_ss_ws_proxy.json.j2 (xray) [Sarina]

* Add: h2_ss_ws_new.json.j2 (xray) [Sarina]

* Add: h2_ss_proxy.json.j2 (xray) [Sarina]

* Add: h2_ss_grpc_proxy.json.j2 (xray) [Sarina]

* Add: h2_ss_new.json.j2 (xray) & fix: h2_ss_grpc_new.json.j2 bug (xray) [Sarina]

* Add: h2_ss_grpc_new.json.j2 (xray) [Sarina]

* Add: vmess_ws_new.json.j2 (xray) [Sarina]

* Add: vmess_new.json.j (xray) [Sarina]

* Add: vless_ws_new.json (xray) [Sarina]

* Add: vless_new.json.j2 (xray) [Sarina]

* Add: trojan_ws_new.json.j2 (xray) [Sarina]

* Add: trojan_new.json.j2 (xray) [Sarina]

* Add: ss_ws_new.json.j2 (xray) & edit: ss_new.json.j2 typo. [Sarina]

* Add: ss_new.json.j2 (xray) [Sarina]

* Add: kcp_main.json.j2 (xray) [Sarina]

* Add : http_main.json.j2 (xray) [Sarina]

* Add: 02_dns.json.j2 (xray) [Sarina]

* Add: vless_grpc_new.json.j2. [Sarina]

* Add: check the new files to see what i added. [Sarina]

* Add: vless_ws_new.json.j2. [Sarina]

* Add: vless_new.json.j2. [Sarina]

* Add: trojan_grpc_new.json.j2. [Sarina]

* Add: trojan_ws_new.json.j2. [Sarina]

* Add: ss_ws_new.json.j2. [Sarina]

* Add : 10_ss_new.json.j2. [Sarina]

* Add: jinja 02_dns.json.j2. [Sarina]

* Add idea for haproxy multifile jinja. [socksdeck]

* Add: trojan jinja. [socksdeck]

* Add jinja routing. [socksdeck]

* Add j2 template. [socksdeck]

* Add vless install. [socksdeck]

* Add back button. [socksdeck]

* Reset terminal after installation. [socksdeck]

* Allow fake domains for hysteria and tuic. [socksdeck]

* Update version. [socksdeck]

* Update. [socksdeck]

* If the domain doesn't have cert skip. [socksdeck]

* Listen to ipv4. [socksdeck]

* Update. [socksdeck]

* Fix. [socksdeck]

* Update. [socksdeck]

* Add hystria tuic. [socksdeck]

* Fix. [socksdeck]

* Better update message. [socksdeck]

* Update. [socksdeck]

* Better versioning. [socksdeck]

* Quciker installation, merge installation and apply configs. [socksdeck]

* Store package mode in the database. [socksdeck]

* Add both socksdeck-config and socksdeck-server zip file. [socksdeck]

* Change socksdeck-config to socksdeck-server in bashrc. [socksdeck]

* Create an alternative for socksdeck-config and socksdeck-server. [socksdeck]

* Change name to socksdeck-server. [socksdeck]

* Create dev version. [socksdeck]

* Merge branch 'before_db_change' [socksdeck]

* Update menu. [socksdeck]

* Fix bug. [socksdeck]

* Better output. [socksdeck]

* Faster develop update. [socksdeck]

* Update. [socksdeck]

* Update. [socksdeck]

* Update. [socksdeck]

* Fix append update log. [socksdeck]

* Fix api limit github. [socksdeck]

* Update. [socksdeck]

* Fix dev version. [socksdeck]

* Better ui. [socksdeck]

* Improve codes. [socksdeck]

* Refactor update to three channel: dev/beta/release. [socksdeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README_fa.md. [SocksDeck]

* Update README.md. [SocksDeck]

* Merge pull request #3238 from alix1383/main. [SocksDeck]

  Update 03_routing.json.template

* Update 03_routing.json.template. [Alix]

* Add no-gui updater. [socksdeck]

* Merge branch 'before_db_change' [socksdeck]

* Make mysql listen to localhost only. [socksdeck]

* Merge branch 'before_db_change' [socksdeck]

* Move resources from panel. [socksdeck]

* Fux pymysql. [socksdeck]

* Force update user mysql. [socksdeck]

* Remove old database after upgrade. [socksdeck]

* Change backend to mysql. [socksdeck]


## v10.5.72 (2024-01-28)

### Fix

* Name issue in apply config. [socksdeck-com]


## v10.5.71 (2024-01-25)

### Other

* Fix change ip. [socksdeck]


## v10.5.69 (2024-01-25)

### Other

* Disable tui in install. [socksdeck]

* Speedup restarting panel. [socksdeck]


## v10.5.68 (2024-01-25)

### Changes

* Double test warp connectivity. [socksdeck]


## v10.5.67 (2024-01-25)

### Other

* Update install.sh. [socksdeck]


## v10.5.66 (2024-01-25)

### Other

* Disbale ansii mode after exit. [socksdeck]


## v10.5.65 (2024-01-24)

### Fix

* Menu. [socksdeck]


## v10.5.64 (2024-01-24)

### Other

* Update. [socksdeck]


## v10.5.63 (2024-01-24)

### Fix

* Release update. [socksdeck]

### Other

* Fix update bug. [socksdeck]


## v10.5.62 (2024-01-24)

### Other

* New add: progress bar. [socksdeck]


## v10.5.61 (2024-01-22)

### Fix

* Cert bug. [socksdeck]


## v10.5.60 (2024-01-22)

### Fix

* Downgrade issue. [socksdeck]


## v10.5.59 (2024-01-22)

### Fix

* Update bug. [socksdeck]


## v10.5.58 (2024-01-22)

### Fix

* Bug. [socksdeck]


## v10.5.57 (2024-01-22)

### Fix

* Folder bug. [socksdeck]


## v10.5.56 (2024-01-22)

### Other

* Update update. [socksdeck]


## v10.5.55 (2024-01-21)

### Fix

* Forbidden sites. [socksdeck]

### Other

* Update updater. [socksdeck]


## v10.5.54 (2024-01-10)

### Fix

* Bug in installing old version of panel. [socksdeck]


## v10.5.53 (2024-01-10)

### Fix

* Update cert. [socksdeck]


## v10.5.52 (2024-01-10)

### Other

* Update acme.sh. [socksdeck]


## v10.5.51 (2024-01-10)

### Fix

* Bug in version. [socksdeck]

### Other

* Update release version gathering. [socksdeck]


## v10.5.50 (2023-11-27)

### Fix

* Dns resolved. [socksdeck]


## v10.5.47 (2023-10-26)

### Fix

* Bug. [socksdeck]


## v10.5.46 (2023-10-26)

### Fix

* Path. [socksdeck]


## v10.5.45 (2023-10-25)

### Fix

* Release update. [socksdeck]


## v10.5.44 (2023-10-25)

### Fix

* Release update. [socksdeck]


## v10.5.43 (2023-10-23)

### Fix

* Cert issue. [socksdeck]


## v10.5.42 (2023-10-23)

### Fix

* Download beta issue. [socksdeck]

* Name issue. [socksdeck]

### Other

* Fix. [socksdeck]


## v10.5.41 (2023-10-19)

### Fix

* App cfg. [socksdeck]


## v10.5.40 (2023-09-27)

### Fix

* Haproxy. [socksdeck]


## v10.5.39 (2023-09-27)

### Fix

* Xray stopped. [socksdeck]


## v10.5.38 (2023-09-15)

### Fix

* Dependency installation for next version. [socksdeck]


## v10.5.37 (2023-09-13)

### Fix

* Beta upgrade from menu. [socksdeck]

### Other

* Store package mode. [socksdeck]

* Store package mode change. [socksdeck]


## v10.5.36 (2023-09-13)

### Fix

* Downgrade xray bug. [socksdeck]


## v10.5.35 (2023-09-13)

### Other

* Add beta to the menu. [socksdeck]


## v10.5.34 (2023-09-13)

### Other

* Fix. [socksdeck]


## v10.5.33 (2023-09-13)

### Other

* Fix. [socksdeck]


## v10.5.32 (2023-09-13)

### Other

* Fix indent. [socksdeck]


## v10.5.31 (2023-09-13)

### Other

* Fix. [socksdeck]

* Add both socksdeck-server and socksdeck-config. [socksdeck]


## v10.5.30 (2023-09-13)

### Other

* Temp disable changelog. [socksdeck]


## v10.5.29 (2023-09-13)

### Other

* Change name of socksdeck-config to socksdeck-server. [socksdeck]


## v10.5.28 (2023-09-13)

### Other

* Update to make it possible beta version. [socksdeck]


## v10.5.27 (2023-09-12)

### Fix

* Downgrade in release version. [socksdeck]

### Other

* Update. [socksdeck]

* Better downgrade. [socksdeck]

* Add easy downgrade to release from develop. [socksdeck]


## v10.5.26 (2023-09-12)

### Fix

* Realityh2. [socksdeck]


## v10.5.25 (2023-09-12)

### Fix

* Bug in reality h2. [socksdeck]


## v10.5.24 (2023-09-12)

### Other

* Remove reality h2. [socksdeck]


## v10.5.23 (2023-09-12)

### Fix

* Bug. [socksdeck]


## v10.5.22 (2023-09-12)

### Fix

* Bug in reality h2. [socksdeck]


## v10.5.21 (2023-09-12)

### New

* Add reality h2. [socksdeck]


## v10.5.20 (2023-09-09)

### Fix

* Bug. [socksdeck]


## v10.5.19 (2023-09-09)

### Other

* Change acme.sh mode. [socksdeck]


## v10.5.18 (2023-09-09)

### Fix

* Not showing admin link. [socksdeck]


## v10.5.17 (2023-09-09)

### Other

* Change host to local for acme. [socksdeck]


## v10.5.16 (2023-09-09)

### Fix

* Multiple menu exit need. [socksdeck]

### Other

* Speed up cert. [socksdeck]


## v10.5.15 (2023-09-08)

### Fix

* Disconnection after user add. [socksdeck]


## v10.5.14 (2023-09-06)

### Fix

* Buffer size. [socksdeck]

### Other

* Remove port 88 and 443 from listening of xray. [socksdeck]

* Restart redis on update. [socksdeck]


## v10.5.13 (2023-09-04)

### Other

* Remove all listens to 0.0.0.0 except for ssh and haproxy. [socksdeck]


## v10.5.12 (2023-09-02)

### Fix

* Bug. [socksdeck]


## v10.5.11 (2023-09-02)

### Other

* Disable ipv6 firewall temporary. [socksdeck]


## v10.5.10 (2023-09-02)

### Fix

* Version from github. [socksdeck]


## v10.5.9 (2023-09-02)

### Other

* Remove duplicate entries. [socksdeck]


## v10.5.8 (2023-09-02)

### New

* Add dns if failed everytime. [socksdeck]

### Fix

* Ipv6 rules. [socksdeck]


## v10.5.7 (2023-08-31)

### Other

* Disable install dialog. [socksdeck]


## v10.5.6 (2023-08-31)

### Fix

* Nginx typo. [socksdeck]


## v10.5.5 (2023-08-31)

### Other

* Speed up static file serving. [socksdeck]


## v10.5.4 (2023-08-30)

### Other

* Fix status bug. [socksdeck]


## v10.5.3 (2023-08-30)

### Other

* Speed up menu. [socksdeck]


## v10.5.2 (2023-08-30)

### Fix

* Bug. [socksdeck]


## v10.5.1 (2023-08-30)

### Other

* Better ui. [socksdeck]


## v10.5.0 (2023-08-30)

### Other

* Use scraping to avoid api limit. [socksdeck]


## v10.4.9 (2023-08-30)

### Other

* Add remote version only if needed. [socksdeck]


## v10.4.8 (2023-08-30)

### Other

* Add package mode. [socksdeck]


## v10.4.7 (2023-08-30)

### Other

* Better ui. [socksdeck]


## v10.4.6 (2023-08-30)

### Fix

* Panel version. [socksdeck]

### Other

* Bettter dispkay. [socksdeck]


## v10.4.5 (2023-08-30)

### New

* Add update available in menu. [socksdeck]


## v10.4.4 (2023-08-30)

### Other

* Update downgrade. [socksdeck]


## v10.4.3 (2023-08-30)

### Other

* Fix shortlink bug. [socksdeck]


## v10.4.2 (2023-08-30)

### Fix

* No commit message. [socksdeck]

* No commit message. [socksdeck]


## v10.4.1 (2023-08-30)

### Other

* Add more menu option. [socksdeck]


## v10.4.0 (2023-08-29)

### Other

* Speed up only sub links by bypassing unneccasry checks. [socksdeck]


## v10.3.9 (2023-08-29)

### New

* Add quick panel link. [socksdeck]


## v10.3.8 (2023-08-29)

### Fix

* Menu. [socksdeck]


## v10.3.7 (2023-08-29)

### Other

* Fix update issue. [socksdeck]


## v10.3.6 (2023-08-29)

### Fix

* Tpum. [socksdeck]


## v10.3.5 (2023-08-29)

### Fix

* Tput: unknown terminal "unknown" [socksdeck]


## v10.3.4 (2023-08-29)

### Other

* Forcing warp installation for all. [socksdeck]


## v10.3.3 (2023-08-29)

### Fix

* Wrap open local. [socksdeck]


## v10.3.2 (2023-08-29)

### Fix

* Socks. [socksdeck]


## v10.3.1 (2023-08-29)

### Fix

* Ssh wrap. [socksdeck]


## v10.3.0 (2023-08-29)

### Fix

* Panel present. [socksdeck]


## v10.2.9 (2023-08-29)

### Other

* Update apply configs mode. [socksdeck]


## v10.2.8 (2023-08-29)

### Other

* Fixbug. [socksdeck]


## v10.2.7 (2023-08-29)

### Fix

* Wireguard dns issue. [socksdeck]

* Bug. [socksdeck]

### Other

* Better ui. [socksdeck]


## v10.2.6 (2023-08-29)

### New

* Add log in dialog. [socksdeck]


## v10.2.5 (2023-08-29)

### Other

* 2fix: resolve. [socksdeck]


## v10.2.4 (2023-08-29)

### Fix

* Dns. [socksdeck]


## v10.2.3 (2023-08-29)

### Other

* Update xray core to 1.8.4. [socksdeck]


## v10.2.2 (2023-08-29)

### Other

* Fix. [socksdeck]


## v10.2.1 (2023-08-29)

### Fix

* Typo. [socksdeck]


## v10.2.0 (2023-08-29)

### New

* Add progress bar for installation. [socksdeck]

* Add short link support. [socksdeck]

* Add alias for socksdeck. [socksdeck]

  you can now open menu by typing socksdeck

* Add whitelist port. [socksdeck]

* Update xray to v1.8.3. [socksdeck]

* Add redis. [socksdeck]

* Change warp to wireguard in kernel space. should speed up the warp. [socksdeck]

* Enable or disable firewall for ssh-server. [socksdeck]

* Add ssh-server port in firewall. [socksdeck]

* Move shadowtls configs to file. [socksdeck]

* Completely disable warp when is disabled. [socksdeck]

* Add ssh liberty bridge. [socksdeck]

* Add redis. [socksdeck]

### Changes

* Better resource download. [socksdeck]

* Change rdb path. [socksdeck]

* Add enable ssh server. [socksdeck]

* Update ssh liberty server. [socksdeck]

### Fix

* Download install. [socksdeck]

* Update issue. [socksdeck]

* Warp issue singbox. [socksdeck]

* Ipv6. [socksdeck]

* Bug. [socksdeck]

* Github download. [socksdeck]

* Typo. [socksdeck]

* Warp now works in ipv4 vps. [socksdeck]

* Nginx error on dns fail. [socksdeck]

* Only ipv4. [socksdeck]

* Bug. [socksdeck]

* Bug in ubuntu 20.04. [socksdeck]

* Typo. [socksdeck]

* Ssh host keys permission. [socksdeck]

* Redis permissions. [socksdeck]

* Typo in ssh. [socksdeck]

* The permission issue  in redis. [socksdeck]

* Template. [socksdeck]

* Bug in redis installation. [socksdeck]

### Other

* Update haproxy version. [socksdeck]

* Block quic in outbound to increase the speed. [socksdeck]

* Do not disable ipv6 completely. [socksdeck]

* Enable ipv6 always. [socksdeck]

* Fix add short link. [socksdeck]

* Add warp check status. [socksdeck]

* Update wgcf. [socksdeck]

* Use db=1 in redis. [socksdeck]

* Add ssh liberty service. [socksdeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Merge pull request #3161 from randomguy-on-internet/patch-1. [SocksDeck]

  fix typo

* Fix typo. [who knows?]

* Merge pull request #2455 from pobav25227/main. [SocksDeck]

  please EXPOSE ing port, be a first command in Dockerfile

* EXPOSE ing port, be a first command in Dockerfile. [pobav25227]

* Update delete_issue.yml. [SocksDeck]

* Update delete_issue.yml. [SocksDeck]

* Create delete_issue.yml. [SocksDeck]

* Update firewall. [socksdeck]


## v10.1.3 (2023-06-26)

### New

* Remove cronjob by acme.sh. [socksdeck]


## v10.1.2 (2023-06-24)

### Fix

* SocksDeck-xray stop hook. [socksdeck]


## v10.1.1 (2023-06-13)

### Fix

* Different permission in panel. [socksdeck]


## v10.1.0 (2023-06-13)

### New

* Show status only for enabled services. [socksdeck]

* Add download yt by warp. [socksdeck]

* Use warp if youtube not working. [socksdeck]

* Force python3.10. [socksdeck]

* Add lock to prevent concurrent installation and update. [socksdeck]

* Add lock for installation. [socksdeck]

* Resolve restart.sh. [socksdeck]

### Changes

* Remove daily actions. [socksdeck]

### Fix

* Lock. [socksdeck]

* Grpc issue with xray. [socksdeck]

* Typo. [socksdeck]

* Autocdn. [socksdeck]

* Xray bugs. [socksdeck]

### Other

* Update. [socksdeck]

* Remove: daily actions. [socksdeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [lymanjre]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [lymanjre]


## v10.0.10 (2023-05-30)

### Fix

* When domain is empty. [socksdeck]


## v10.0.9 (2023-05-29)

### Fix

* Locale problem. [socksdeck]

* Checking ipv6. [socksdeck]


## v10.0.8 (2023-05-29)

### Fix

* Update remove configs. [socksdeck]


## v10.0.7 (2023-05-29)

### Fix

* Warp. [socksdeck]


## v10.0.6 (2023-05-29)

### Fix

* Warp in no ipv6. [socksdeck]


## v10.0.5 (2023-05-29)

### Other

* Remove ipv6. [socksdeck]


## v10.0.4 (2023-05-29)

### Fix

* Downgrade. [socksdeck]


## v10.0.3 (2023-05-29)

### Fix

* Bug if not updated. [socksdeck]


## v10.0.2 (2023-05-29)

### Other

* Revert firewall setting. [socksdeck]


## v10.0.1 (2023-05-29)

### Fix

* Bugs. [socksdeck]

* Bugs. [socksdeck]

* Geolite. [socksdeck]

### Other

* Fix sudo. [socksdeck]


## v10.0.0 (2023-05-29)

### New

* Make socksdeck with socksdeck-panel user. [socksdeck]

* Only ipv4 for singbox. [socksdeck]

* Disable logs on haproxy. [socksdeck]

* Enable tfo. [socksdeck]

* Add support for singbox. [socksdeck]

* Add h2 pure. [socksdeck]

* Update xray protocols. [socksdeck]

* Add python dev in the req. [socksdeck]

* Update reality time difference to 2h. [socksdeck]

* Add warp status. [socksdeck]

* Update haproxy to 2.7.0. [socksdeck]

* Update haproxy to version 2.4. [socksdeck]

* Fix: pager. [socksdeck]

* Add singbox update. [socksdeck]

* Add old-xtls-domains. [socksdeck]

* Remove singbox and xray test due to the memory issues. [socksdeck]

* Add reality grpc. [socksdeck]

* Add grpc singbox reality. [socksdeck]

* Fix warp singbox. [socksdeck]

* Singbox vmess 2039 get. [socksdeck]

* Add tests, add warp change ip,fix bugs. [socksdeck]

* Fix bugs. [socksdeck]

* Update warp to singbox. [socksdeck]

* Add check to haproxy. [socksdeck]

* Add delay for restart service automatically. [socksdeck]

* Add socks in for singbox. [socksdeck]

* Add downgrade. [socksdeck]

* Singbox checker. [socksdeck]

* Add multi domain reality support. better haproxy. [socksdeck]

* Add singbox to install. [socksdeck]

* Add singbox core. [socksdeck]

* Update warp list. [socksdeck]

### Changes

* Port of singbox reality to 2061. [socksdeck]

* Test to template. [socksdeck]

### Fix

* Forced old xray domains. [socksdeck]

* It. [socksdeck]

* Force xray domains. [socksdeck]

* Warp bug. [socksdeck]

* Disable ipv6 if the server do not work with it. [socksdeck]

* Warp. [socksdeck]

* Typo. [socksdeck]

* Typo. [socksdeck]

* Vmess. [socksdeck]

* Typo. [socksdeck]

* Sublink only domains. [socksdeck]

* Sublink domains. [socksdeck]

* Xray error. [socksdeck]

* Port 80 ipv6. [socksdeck]

* Update. [socksdeck]

* Cert issue. [socksdeck]

* Color in menu. [socksdeck]

* Grpc and domain. [socksdeck]

* Grpc. [socksdeck]

* Grpcrelity. [socksdeck]

* Grpc singbox. [socksdeck]

* Reality grpc. [socksdeck]

* Grpc issue. [socksdeck]

* Grpc. [socksdeck]

* Grpc. [socksdeck]

* Bug. [socksdeck]

* Singbox grpc. [socksdeck]

* Singbox. [socksdeck]

* Vmess. [socksdeck]

* Bug. [socksdeck]

* Reality bug. [socksdeck]

* Xray realiyt. [socksdeck]

* Bugs. [socksdeck]

* Test singbox. [socksdeck]

* Grpc. [socksdeck]

* Warp. [socksdeck]

* Haproxy. [socksdeck]

* Singbox. [socksdeck]

* Warp. [socksdeck]

* Typo. [socksdeck]

### Other

* Enable tcp fast open. [socksdeck]

* Merge pull request #1037 from HoMa431/main. [SocksDeck]

  Update run.sh

* Update run.sh. [HoMa431]

  change firewall setting & adding ipv6 support

* Fix all protocols. [socksdeck]

* Hidden errors. [socksdeck]

* Only download geolite database once a day. [socksdeck]

* Add timeout. [socksdeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README_cn.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_cn.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update cloud-config.template.yaml. [SocksDeck]

* Update README_cn.md. [TheTraxex]

* Update README_fa.md. [TheTraxex]

* Update README_fa.md. [TheTraxex]

* Update README.md. [TheTraxex]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [TheTraxex]

* Update README.md. [TheTraxex]

* Update README.md. [TheTraxex]

* Update README.md. [TheTraxex]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Warp mode checker in xray. [socksdeck]

* Remove geosite. [socksdeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Delete tutorials.webp. [lymanjre]

* Force our sing-box. [socksdeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [lymanjre]

* Add files via upload. [lymanjre]

* Update README.md. [lymanjre]

* Update README_cn.md. [lymanjre]

* Update README_cn.md. [lymanjre]

* Update README.md. [lymanjre]

* Add files via upload. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Add files via upload. [lymanjre]

* Ygrpc. [socksdeck]

* Fix reality grpc. [socksdeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Merge pull request #1070 from WorldEndSukaSuka/main. [SocksDeck]

  FIX Chinese README

* Update README_cn.md. [末日时在做什么？有没有空？可以来拯救吗？]

* Update README_cn.md. [末日时在做什么？有没有空？可以来拯救吗？]

* Update README_cn.md. [末日时在做什么？有没有空？可以来拯救吗？]

* Update README_cn.md. [末日时在做什么？有没有空？可以来拯救吗？]

* Update README_cn.md. [末日时在做什么？有没有空？可以来拯救吗？]

* Update README_cn.md. [末日时在做什么？有没有空？可以来拯救吗？]

* Update README_fa.md. [末日时在做什么？有没有空？可以来拯救吗？]

* Update README.md. [末日时在做什么？有没有空？可以来拯救吗？]

* Update README_cn.md. [末日时在做什么？有没有空？可以来拯救吗？]

* Update README_cn.md. [末日时在做什么？有没有空？可以来拯救吗？]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [SocksDeck]

* Add files via upload. [SocksDeck]

* Update run.sh. [SocksDeck]

* Fix. [socksdeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [lymanjre]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [lymanjre]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [TheTraxex]

* Update README_cn.md. [lymanjre]

* Update README_cn.md. [lymanjre]


## v9.4.3 (2023-05-06)

### New

* Fix "requests<=2.29.0" [socksdeck]

* Add logo. [socksdeck]

### Other

* Add: logo. [socksdeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README_fa.md. [lymanjre]


## v9.4.2 (2023-05-06)

### Fix

* Warp. [socksdeck]


## v9.4.1 (2023-05-06)

### Other

* Fix bug. [socksdeck]


## v9.4.0 (2023-05-06)

### New

* Speedup warp on ipv6. [socksdeck]

* Warp rules. [socksdeck]

* Force google direct. [socksdeck]

* Add dns. [socksdeck]

### Other

* Bypass google and cloudflare from WARP. [socksdeck]

* Add quic and h3. [socksdeck]

* Merge pull request #882 from zoheirkabuli/patch-1. [SocksDeck]

  add quic to sniffing for better security

* Add quic to sniffing for better security. [zoheir kabuli]

* Update README_cn.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_cn.md. [lymanjre]

* Create README_cn.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]


## v9.3.0 (2023-05-05)

### Changes

* Better  warp. [socksdeck]

### Fix

* Warp enable. [socksdeck]


## v9.2.0 (2023-05-05)

### New

* Add mode for warp. [socksdeck]

* Add warp state. [socksdeck]


## v9.1.1 (2023-05-04)

### New

* Add support for warp plus code. [socksdeck]


## v9.1.0 (2023-05-04)

### New

* Warp. [socksdeck]

* Add warp. [socksdeck]

* Add new warp. [socksdeck]

### Fix

* Warp. [socksdeck]

* Typo. [socksdeck]

* No commit message. [socksdeck]

* Typo. [socksdeck]

### Other

* Enable warp from config. [socksdeck]


## v9.0.8 (2023-05-01)

### Other

* Remove: warp. [socksdeck]


## v9.0.7 (2023-05-01)

### Changes

* Remove logs. [socksdeck]


## v9.0.6 (2023-05-01)

### New

* Warp. [socksdeck]

### Fix

* Xray logs. [socksdeck]

### Other

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Use warp team account. [socksdeck]

* Add chatgpt to use cloudflare. [socksdeck]

* Always use warp for forbidden sites. [socksdeck]

* Always allow iranian sites too. [socksdeck]

* Merge pull request #838 from randomguy-on-internet/main. [SocksDeck]

  fix Issue#837

* Update install.sh. [randomguy-on-internet]

  [Issue#837](https://github.com/socksdeck/socksdeck-config/issues/837)

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]


## v9.0.5 (2023-04-26)

### Changes

* Disable some changes. [socksdeck]


## v9.0.4 (2023-04-26)

### Other

* Disable cdn detection. [socksdeck]


## v9.0.3 (2023-04-26)

### Other

* Fix. [socksdeck]


## v9.0.2 (2023-04-26)

### New

* Test xray before reload. [socksdeck]

* Remove netdata, update shadowtls. [socksdeck]

* Better configs. [socksdeck]

* Better ip. [socksdeck]

* Better cert management. [socksdeck]

### Fix

* Shadowtls v3. [socksdeck]

* Bug with old certificates. [socksdeck]

* No commit message. [socksdeck]

### Other

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Fix bug. [socksdeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]


## v9.0.1 (2023-04-22)

### Fix

* Ssl. [socksdeck]


## v9.0.0 (2023-04-19)

### New

* Increase max memory of panel. [socksdeck]

* Add empty short id. [socksdeck]

* Update 1.8.1. [socksdeck]

* Reality!!!! [socksdeck]

### Fix

* Reality grpc. [socksdeck]

* Reality. [socksdeck]

### Other

* Reality, grpc. [socksdeck]


## v8.6.2 (2023-04-16)

### Other

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Delete 13.png. [TheTraxex]

* Add files via upload. [TheTraxex]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [TheTraxex]

* Update README.md. [TheTraxex]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]


## v8.6.1 (2023-04-16)

### Changes

* Disable let's encrypt. [socksdeck]

* Add more memory for panel. [socksdeck]


## v8.6.0 (2023-04-11)

### Fix

* Python3-dev. [socksdeck]


## v8.5.9 (2023-04-10)

### Other

* Fix. [socksdeck]


## v8.5.8 (2023-04-10)

### Fix

* No commit message. [socksdeck]

* Not stopping old socksdeckpanel instances. [socksdeck]


## v8.5.7 (2023-04-10)

### Other

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update FUNDING.yml. [SocksDeck]


## v8.5.6 (2023-04-10)

### Fix

* Unicode. [socksdeck]


## v8.5.5 (2023-04-10)

### Fix

* Typo. [socksdeck]


## v8.5.4 (2023-04-10)

### Other

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [SocksDeck]

* Update usage only if previous update finish. [socksdeck]


## v8.5.3 (2023-04-09)

### Other

* Uninstall netdata. [socksdeck]


## v8.5.2 (2023-04-09)

### Other

* Fix acme.sh. [socksdeck]

* Fix. [socksdeck]

* Fix. [socksdeck]

* Better fix acme.sh. [socksdeck]

* Better manage cert. [socksdeck]


## v8.5.1 (2023-04-09)

### Other

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]


## v8.5.0 (2023-04-09)

### New

* Update fixing memory issue in panel. [socksdeck]

* Force release package. [socksdeck]

* Add wrap for netflix, chatgpt and google captcha. [socksdeck]

### Changes

* Remove old configs. [socksdeck]

### Fix

* Other. [socksdeck]

* Other countries. [socksdeck]

* Issue with latin-1. [socksdeck]

* Blocking iran sites. [socksdeck]

* Panel not restart. [socksdeck]

* Remove warp. [socksdeck]

* Warp not activated. [socksdeck]

* Bug. [socksdeck]

### Other

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [SocksDeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README_fa.md. [SocksDeck]

* Update README_fa.md. [SocksDeck]

* Update README.md. [SocksDeck]

* Update README.md. [SocksDeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [lymanjre]

* Fix restart panel after update. [socksdeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_fa.md. [SocksDeck]

* Update README_fa.md. [SocksDeck]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README.md. [lymanjre]

* Update. [socksdeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [lymanjre]

* Update README.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Update README_fa.md. [lymanjre]

* Optimize uwsgi. [socksdeck]

* Disable wrap. [socksdeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [lymanjre]

* Update README_fa.md. [lumanjre]

* Update README_fa.md. [lumanjre]

* Update README_fa.md. [lumanjre]

* Update README.md. [SocksDeck Official]

* Update README.md. [SocksDeck Official]

* Update README.md. [SocksDeck Official]


## v8.3.3 (2023-03-30)

### Other

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README_fa.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README.md. [SocksDeck]


## v8.3.2 (2023-03-30)

### New

* Add daily actions to release some memories. [socksdeck]

### Changes

* Better code. [socksdeck]

### Other

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [SocksDeck Official]

* Update README.md. [SocksDeck Official]

* Better download GeoIP. [socksdeck]


## v8.3.0 (2023-03-29)

### New

* Add pre-release version update. [socksdeck]


## v8.2.8 (2023-03-29)

### New

* Remove predefined asn db. [socksdeck]

### Other

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [lumanjre]

* Update README_fa.md. [lumanjre]

* Update README_fa.md. [lumanjre]

* Update README_fa.md. [lumanjre]

* Update README_fa.md. [SocksDeck]

* Update README.md. [SocksDeck]

* Update README_fa.md. [SocksDeck]

* Update README.md. [SocksDeck]


## v8.2.7 (2023-03-29)

### New

* Automatically update IPs. [socksdeck]


## v8.2.6 (2023-03-28)

### New

* New andorid webapp youtube link. [socksdeck]


## v8.2.5 (2023-03-28)

### Other

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README_fa.md. [lumanjre]


## v8.2.3 (2023-03-28)

### Other

* No error in haproxy if decoy server not working. [socksdeck]


## v8.2.2 (2023-03-28)

### Other

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README_fa.md. [lumanjre]

* Update README_fa.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]


## v8.2.1 (2023-03-28)

### New

* Add geolite database. [socksdeck]


## v8.2.0 (2023-03-28)

### Fix

* Ssl cert for auto cdn ip. [socksdeck]

### Other

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README_fa.md. [SocksDeck]

* Update README.md. [SocksDeck]

* Update README_fa.md. [lumanjre]

* Update README_fa.md. [lumanjre]

* Update README.md. [lumanjre]


## v8.1.3 (2023-03-28)

### Fix

* Ignoring xray test due to memory limit. [socksdeck]


## v8.1.2 (2023-03-27)

### Fix

* Typo. [socksdeck]

### Other

* Update README_fa.md. [SocksDeck]

* Update README.md. [SocksDeck]

* Update README.md. [SocksDeck]


## v8.1.1 (2023-03-27)

### Other

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README_fa.md. [SocksDeck]

* Update README.md. [SocksDeck]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README_fa.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README_fa.md. [lumanjre]


## v8.1.0 (2023-03-27)

### New

* Do not reload xray if there is a problem. [socksdeck]

### Changes

* Check whether xray can start or not otherwise do not reset xray. [socksdeck]


## v8.0.20 (2023-03-27)

### Other

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README_fa.md. [lumanjre]

* Update README.md. [lumanjre]


## v8.0.19 (2023-03-27)

### Fix

* Bug. [socksdeck]


## v8.0.18 (2023-03-27)

### Other

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [SocksDeck]


## v8.0.17 (2023-03-27)

### Fix

* Unzip bug. [socksdeck]


## v8.0.16 (2023-03-27)

### Fix

* Download issue. [socksdeck]


## v8.0.13 (2023-03-27)

### Fix

* Release. [socksdeck]


## v8.0.12 (2023-03-27)

### Fix

* Workflow. [socksdeck]


## v8.0.11 (2023-03-27)

### Other

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [SocksDeck]

* Update README_fa.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README_fa.md. [lumanjre]

* Update README_fa.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README_fa.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README_fa.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README_fa.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README_fa.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README_fa.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README_fa.md. [lumanjre]

* Update README_fa.md. [lumanjre]

* Update README_fa.md. [lumanjre]

* Update README_fa.md. [lumanjre]

* Update README_fa.md. [lumanjre]

* Update README_fa.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]

* Create  README_fa.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]


## v8.0.10 (2023-03-27)

### New

* Add download assets. [socksdeck]

* Download videos in background. [socksdeck]

* Disable robot indexing. [socksdeck]


## v8.0.8 (2023-03-21)

### New

* Add country. [socksdeck]

* Remove the cn routing. [socksdeck]

### Fix

* Problem with ipv6. [socksdeck]

### Other

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [lumanjre]


## v8.0.7 (2023-03-20)

### New

* Download  youtube in background. [socksdeck]

* Add AVX2 support for clashmeta. [socksdeck]

### Fix

* Install  dialog on init. [socksdeck]


## v8.0.6 (2023-03-12)

### Other

* Disable panel develop mode. [socksdeck]


## v8.0.5 (2023-03-11)

### Fix

* Bug in not loading socksdeck settings. [socksdeck]


## v8.0.4 (2023-03-11)

### New

* Add andorid webapp videos. [socksdeck]


## v8.0.1 (2023-03-11)

### New

* Force reinstall latest update on update release and update develop. [socksdeck]

* Download the latest package in any case. [socksdeck]

### Fix

* SocksDeck-xray run after renew certificate. [socksdeck]

* Acme.sh. [socksdeck]


## v8.0.0 (2023-03-10)

### New

* Better uwsgi manager. [socksdeck]

* Add reuse port. [socksdeck]

* Uwsgi using domain socket. [socksdeck]

* Domain socket for nginx. [socksdeck]

* Automatic release workers if not needed. [socksdeck]

* Change develop version. [socksdeck]

* Add port 80 and 443 by default and resolve http proxies bug. [socksdeck]

* Show finish at the end. [socksdeck]

* Automatically detect ssh port and add to firewall. [socksdeck]

* Add reload to xray for better reloading configs. [socksdeck]

* Add reload to xray for better error checking. [socksdeck]

* Add support for multiple ports. [socksdeck]

### Changes

* Simplify setup proccess. [socksdeck]

* Do not remove old clash-server. [socksdeck]

### Fix

* Remove reuse port. [socksdeck]

* Bug. [socksdeck]

* H2 network. [socksdeck]

* Testing nginx h2. [socksdeck]

* Pre strat. [socksdeck]

* Default link. [socksdeck]

* First setup link. [socksdeck]

* Bug in restarting xray. [socksdeck]

* Incoming for the first time. [socksdeck]

* Caddy. [socksdeck]

* Caddy. [socksdeck]

* H2. [socksdeck]

* Dispatcher_h2. [socksdeck]

* Trojan h2 no path. [socksdeck]

* Remove haproxy to listen to ports. [socksdeck]

* Bug in haproxy. [socksdeck]

* Additional line. [socksdeck]

* Apply config. [socksdeck]

* Bug in nginx service. [socksdeck]

* Revert check before restart socksdeck xray. [socksdeck]

* Haproxy. [socksdeck]

* Xray folder. [socksdeck]

* Temporary access. [socksdeck]

* Bug in restart xray. [socksdeck]

* Port in haproxy. [socksdeck]

### Other

* Remove caddy, optimize nginx. [socksdeck]

* Add http2 dispatcher. [socksdeck]

* Fix. [socksdeck]

* Add to caddy. [socksdeck]

* Testing. [socksdeck]

* Testing caddy. [socksdeck]

* Fix caddyfile. [socksdeck]

* Testing caddy. [socksdeck]

* Testing caddy. [socksdeck]

* Nothign. [socksdeck]

* Better process panel. [socksdeck]


## v7.5.0 (2023-03-08)

### New

* Autobackup every 6hour and before update. [socksdeck]

* Backup before update. [socksdeck]

* Add auto backup configs in socksdeck-panel/backup. [socksdeck]


## v7.4.3 (2023-03-08)

### Fix

* Nginx user not exist. [socksdeck]


## v7.4.1 (2023-03-08)

### New

* Remove sniproxy. [socksdeck]

### Fix

* Typo. [socksdeck]


## v7.4.0 (2023-03-08)

### New

* Add default update mode. [socksdeck]

* Add more options in menu. [socksdeck]

### Fix

* Add check for broken installation. [socksdeck]


## v7.3.0 (2023-03-08)

### New

* Show finshed only if update. [socksdeck]

* Show error if imporant services not working well. [socksdeck]

* Reset nginx on error. [socksdeck]

* Support h2 , new path and more and more. [socksdeck]

* Add tcp/ws/grpc path. [socksdeck]

* Force update release or develop. [socksdeck]

* Listen h2 proto by haproxy. [socksdeck]

* Add custom path config to xray. [socksdeck]

* Add custom vmess_path. [socksdeck]

* Fix issue in faketls v2ray and check install packages when needed. [socksdeck]

### Changes

* Add execute permission to all scripts. [socksdeck]

* Change nginx pid file. [socksdeck]

* Change nginx service to our nginx service. [socksdeck]

* Change xray configs in seperate files. [socksdeck]

### Fix

* Nginx loading error. [socksdeck]

* Add new line to haproxy. [socksdeck]

* Comment all change to haproxy. [socksdeck]

* Typo. [socksdeck]

* Bug in new trojan path. [socksdeck]

* Bug in grpc. [socksdeck]

### Other

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]

* Update README.md. [lumanjre]

* Contact link updated. [lumanjre]

* Update README.md. [lumanjre]

  change some arrangements to footer of the page


## v7.2.3 (2023-03-05)

### Fix

* Uwsgi not installed. [socksdeck]


## v7.2.2 (2023-03-05)

### New

* Limit memoryusage of panel to only 200 mb. [socksdeck]

* Change panel backend from gunicorn to uwsgi. [socksdeck]

* Add haproxy stats. [socksdeck]

### Fix

* Not stoping port 80 acme.sh. [socksdeck]

* Stats relative paths. [socksdeck]

### Other

* Add proxy protocol to preserve the source ip client. [socksdeck]


## v7.2.1 (2023-03-05)

### Fix

* A bug in xray config. [socksdeck]


## v7.2.0 (2023-03-05)

### Fix

* Bug in http proxy. [socksdeck]


## v7.1.9 (2023-03-05)

### Fix

* Enable haproxy, shadowtls and clash server again for test. [socksdeck]


## v7.1.8 (2023-03-05)

### New

* Add tuic: the fastest protocol you can imagine in Iran. [socksdeck]

* Add shadowtls protocol support. [socksdeck]

* Use haproxy backend for more security and performance. [socksdeck]

### Fix

* Temporary disable haproxy, shadowtls and tuic for release. [socksdeck]

* Bug in acme.sh that waits 10 minute for CA and retry. [socksdeck]

* Fake password  in tuic configs. [socksdeck]

* Not showing green box on update. [socksdeck]

* Not showing green box in update. [socksdeck]

* Fix bug when shadowtls is not enabled. [socksdeck]

* Erlang telegram proxy url. [socksdeck]


## v7.1.7 (2023-03-04)

### New

* Add pre-hook to kill all process in port 80. [socksdeck]

* Auto restart on exit for all critical services. [socksdeck]


## v7.1.6 (2023-03-03)

### Fix

* Sites with ir and cn in names not working well. [SocksDeck]

### Other

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Fix bug in sites with ir in their names. [SocksDeck]


## v7.1.5 (2023-03-03)

### New

* Show press q to exit. [socksdeck]

### Fix

* Will not add menu  on update anymore. [socksdeck]

* Menu now exit successfully. [socksdeck]


## v7.1.2 (2023-03-01)

### Fix

* Need key after showing information. [socksdeck]


## v7.1.1 (2023-03-01)

### New

* Better menu. [socksdeck]

### Fix

* Bug in getting certificate. [socksdeck]


## v7.1.0 (2023-03-01)

### New

* Add letsencrypt by default, when fail, it will use zerossl. [socksdeck]

### Fix

* Name. [socksdeck]

* Download and install is working now. [socksdeck]


## v7.0.2 (2023-02-28)

### Fix

* Typo. [socksdeck]


## v7.0.1 (2023-02-28)

### New

* Add menu to startup. [socksdeck]

### Fix

* Menu permission. [socksdeck]


## v7.0.0 (2023-02-28)

### New

* Remove test before release due to error. [socksdeck]

* Disable auto test after each commit. [socksdeck]

* Add release package. [socksdeck]

* Add menu. [socksdeck]

* Add release package. [socksdeck]

### Other

* Add menu. [socksdeck]

* Change to pip3. [socksdeck]

* Fix. [socksdeck]

* Do not continue if there is an error in installation. [socksdeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [SocksDeck]

* Just for update panel. [socksdeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Add files via upload. [TheTraxex]

* Create README.md. [TheTraxex]

* Update panel. [socksdeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Delete styles.css. [TheTraxex]

* Delete _Sidebar.md. [TheTraxex]

* Fix gunicorn not found. [socksdeck]

* Fix ipv6 cert. [socksdeck]

* Update. [socksdeck]

* Start socksdeck. [socksdeck]

* Update. [socksdeck]

* Remove all port to access from outside. [socksdeck]

* Fix nginx openports. [socksdeck]

* Remove sni proxy shadow tls. [socksdeck]

* Fix panel. [socksdeck]

* Fix docker file. [socksdeck]

* Fix cron not installed. [socksdeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update _Sidebar.md. [TheTraxex]

* Update _Sidebar.md. [TheTraxex]

* Create _Sidebar.md. [TheTraxex]

* Create styles.css. [TheTraxex]

* Fix cron not installed. [socksdeck]

* Fix. [socksdeck]

* Fix nginx problem if upstream not found. [socksdeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update issue templates. [SocksDeck]

* Update issue templates. [SocksDeck]

* Force locale to UTF-8. [socksdeck]

* Add https for relay domain. [socksdeck]

* Update usage. [socksdeck]

* Fix typo. [socksdeck]

* Add apply_users. [socksdeck]

* Update usage log. [socksdeck]

* Remove ipv6 in nginx. [socksdeck]

* Add googlevideo.com. [socksdeck]

* Update. [socksdeck]

* Update. [socksdeck]

* Update. [socksdeck]

* UPDATE xtls to vision only. [socksdeck]

* Remove delay if ip is not matched. [socksdeck]

* Set panel stable version. [socksdeck]

* Fix. [socksdeck]

* Update. [socksdeck]

* Fix telegram tgo. [socksdeck]

* Add go cache. [socksdeck]

* Fix tgo. [socksdeck]

* Fix background. [socksdeck]

* Update. [socksdeck]

* No daemon gunicorn. [socksdeck]

* Update. [socksdeck]

* Fix acme.sh not getting env. [socksdeck]

* Update. [socksdeck]

* Update. [socksdeck]

* Fix. [socksdeck]

* Enable and disable ipv6. [socksdeck]

* Fix. [socksdeck]

* Disable ipv6 if not working. [socksdeck]

* Fix ipv6 timeout. [socksdeck]

* Fix bug. [socksdeck]

* Update. [socksdeck]

* Add status for all services in apply config. [socksdeck]

* Update uninstall.sh. [SocksDeck]

* Update install.sh. [SocksDeck]

* Rebuild server on restart. [SocksDeck]

* Fix telegram proxy. [socksdeck]

* Update dockerfile. [socksdeck]

* Allow ports by default. [socksdeck]

* Fixed folder. [socksdeck]

* Update. [socksdeck]

* Fix temp access. [socksdeck]

* Update. [socksdeck]

* Fix acme.sh. [socksdeck]

* Update. [socksdeck]

* Update. [socksdeck]

* Temp fix for oracle. [socksdeck]

* Update acmepath. [socksdeck]

* Update cert to acme.sh. [socksdeck]

* Update funding. [socksdeck]

* Change log level for less sysout. [socksdeck]

* Fix links. [socksdeck]

* Fix link. [socksdeck]

* Fix first setup bug. [socksdeck]

* Fix def link. [socksdeck]

* Add install. [socksdeck]

* Merge branch 'v6' [socksdeck]

* Update. [socksdeck]

* Add temporary_access. [socksdeck]

* Update. [socksdeck]

* Update. [socksdeck]

* Better apps in netdata. [socksdeck]

* Fix block irna. [socksdeck]

* Add first setup. [socksdeck]

* Fix telegram issue. [socksdeck]

* Update. [socksdeck]

* Update. [socksdeck]

* Update. [socksdeck]

* Update. [socksdeck]

* Fix telegram. [socksdeck]

* Add customizble telegram lib. [socksdeck]

* Add customizable telegram lib. [socksdeck]

* Update. [socksdeck]

* Update. [socksdeck]

* Update. [socksdeck]

* Fix bug in update usage. [socksdeck]

* Update at. [socksdeck]

* Update usage in each min. [socksdeck]

* Fix update usage. [socksdeck]

* Update. [socksdeck]

* Fix. [socksdeck]

* Add stats. [socksdeck]

* Add finished text. [socksdeck]

* Fix stats not working. [socksdeck]

* Force remove sock file. [socksdeck]

* Fix bug. [socksdeck]

* Fix. [socksdeck]

* Fix certbot. [socksdeck]

* Fix bug in domain. [socksdeck]

* Fix bug in domain. [socksdeck]

* Add python proxy as default proxy. [socksdeck]

* Fix telegram bug. [socksdeck]

* Fix netdata. [socksdeck]

* Update. [socksdeck]

* Fix update usage. [socksdeck]

* Update. [socksdeck]

* Update. [socksdeck]

* Update. [socksdeck]

* Merge branch 'main' into v6. [socksdeck]

* Read config from hpanel, add tuic , fix sni proxy. [socksdeck]

* Add json parser. [socksdeck]

* Update. [SocksDeck]

* Fix bug. [SocksDeck]

* Update. [SocksDeck]

* Remove auto update. [SocksDeck]

* Update FUNDING.yml. [SocksDeck]

* Merge pull request #59 from socksdeck/docker. [SocksDeck]

  Add Docker Support

* Update docker. [socksdeck]

* Update. [socksdeck]

* Merge pull request #55 from weareomid/container_support. [SocksDeck]

  Container support

* Add docker-compose file. [weareomid]

* Set systemctl replacer to be active after install phase. To be used by run scripts. [weareomid]

* Add initial version of the dockerfile. [weareomid]

* Fix , [socksdeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update FUNDING.yml. [SocksDeck]

* Add stats. [socksdeck]

* Fix bug in log. [socksdeck]

* Update socksdeck proxy. [socksdeck]

* Fix bug. [socksdeck]

* Change default site to wikipedia. [socksdeck]

* Fix big url. [socksdeck]

* Making block ir sites as experimental. [socksdeck]

* Fix limit time. [socksdeck]

* Optimize repo size. [socksdeck]

* Add files via upload. [SocksDeck]

* Delete ios_shadow.gif. [SocksDeck]

* Fix. [socksdeck]

* Revert all configs. [socksdeck]

* Fix typo. [socksdeck]

* Fix typo. [socksdeck]

* Update FUNDING.yml. [SocksDeck]

* Update FUNDING.yml. [SocksDeck]

* Update FUNDING.yml. [SocksDeck]

* Rename FUNDING.md to FUNDING.yml. [SocksDeck]

* Create FUNDING.md. [SocksDeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Fix vless in desktop. [SocksDeck]

* Update CONTRIBUTING.md. [SocksDeck]

* Fix def link problem. [socksdeck]

* Update. [socksdeck]

* Fix all configs. [socksdeck]

* Add grpc fake cdn. [socksdeck]

* Force update configs. [socksdeck]

* Add fake cdn domain. [socksdeck]

* Remove alpn in vmess. [socksdeck]

* Fix. [socksdeck]

* Disable showing proxy all sites when block ir sites. [socksdeck]

* Disable iran sites to be accessed. [socksdeck]

* Fix typo. [socksdeck]

* Fix socksdeck proxy link. [socksdeck]

* Fix speed test link. [socksdeck]

* Update. [socksdeck]

* Update. [socksdeck]

* Remove doh. [socksdeck]

* Update. [socksdeck]

* Remove sni proxy. [socksdeck]

* Fix name. [socksdeck]

* Do not use proxy for your site. [socksdeck]

* Fix. [socksdeck]

* Fix compatibility issue. [socksdeck]

* Fix compatibility support. [socksdeck]

* Fix dns over https. [socksdeck]

* Remove old clash. [socksdeck]

* Remove complete unused configs. [socksdeck]

* Remove useless configs. [socksdeck]

* Fix dns server for clash normal. [socksdeck]

* Fix bug. [socksdeck]

* Remove useless configs. [socksdeck]

* Fix lite normal all. [socksdeck]

* Fix normal clash issue. [socksdeck]

* Fix  clash links. [socksdeck]

* Update meta proxies. [socksdeck]

* Always use sslip.io domain. [socksdeck]

* Show fake site in top. [socksdeck]

* Change default fake tls domain. [socksdeck]

* Check resolve ip of domain. [socksdeck]

* Fix redirect. [socksdeck]

* Revert vmess disable by default. [socksdeck]

* Update CONTRIBUTING.md. [SocksDeck]

* Create CONTRIBUTING.md. [SocksDeck]

* Force update clash profiles. [socksdeck]

* Fix clash link. [socksdeck]

* V5. [SocksDeck]

  V5

* Fix config dir. [socksdeck]

* Disable ss by default. [socksdeck]

* Fix bugs. [socksdeck]

* Fix default site. [socksdeck]

* Update proxy header. [socksdeck]

* Update multi domain. [socksdeck]

* Change socksdeck version. [socksdeck]

* Fix links. [socksdeck]

* Update. [socksdeck]

* Add option to diable faketls protocols. [socksdeck]

* Remove user info. [socksdeck]

* Add socksdeck panel. [socksdeck]

* Merge branch 'socksdeck_panel' into v5. [socksdeck]

* SocksDeck panel. [socksdeck]

* Update yaml file. [socksdeck]

* New config model. [socksdeck]

* Add disabled configs. [socksdeck]

* New config format. [socksdeck]

* Update links. [socksdeck]

* Fix telegram. [socksdeck]

* Fixnginx sni-proxyy.conf file. [socksdeck]

* Fix socksdeck.conf file. [socksdeck]

* Great update for v5! [socksdeck]

* Update admin_ui.py. [SocksDeck]

* Merge pull request #23 from socksdeck/add-license-1. [SocksDeck]

  Create LICENSE

* Create LICENSE. [SocksDeck]

* Update README.md. [SocksDeck]

* Update README.md. [SocksDeck]

* Update create_domain.md. [SocksDeck]

* Update create_domain.md. [SocksDeck]

* Make both links to IP. [socksdeck]

* Fix bug. [socksdeck]

* Fix bug. [socksdeck]

* Fix typo. [socksdeck]

* Fix typo. [socksdeck]

* Disable http proxy and revert certbot. [socksdeck]

* Fix iran sites. [socksdeck]

* Add block Iran sites. [socksdeck]

* Update. [socksdeck]

* Prevent dns leaking. [socksdeck]

* Fix some dependencies. [socksdeck]

* Merge pull request #21 from socksdeck/fix-nginx-cert. [SocksDeck]

  Fix nginx cert

* Fix certbot. [socksdeck]

* Fix certbot. [socksdeck]

* Add more info on status. [socksdeck]

* Fix not commited files. [socksdeck]

* Fix pip not working in some systems. [socksdeck]

* Fix port 80. [socksdeck]

* Remove videos. [socksdeck]

* Update. [socksdeck]

* Update. [socksdeck]

* Fix ssl in trojan-go. [socksdeck]

* Fix dash. [socksdeck]

* Update oracle button. [socksdeck]

* Update. [socksdeck]

* Add url. [socksdeck]

* Update description. [socksdeck]

* Update README.md. [SocksDeck]

* Update README.md. [SocksDeck]

* Add files via upload. [SocksDeck]

* Add files via upload. [SocksDeck]

* Update README.md. [SocksDeck]

* Update dash. [socksdeck]

* Add cpu info, add some new configs. [socksdeck]

* Fix bug in lite.yml. [socksdeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Add files via upload. [SocksDeck]

* Create .gitkeep. [SocksDeck]

* Create font-awesome.css. [SocksDeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Fix ios. [SocksDeck]

* Fix clash link. [socksdeck]

* Update ui. [socksdeck]

* Updating clash configs and Site. [socksdeck]

* Fix clash meta ws no cdn links. [socksdeck]

* Fix clash links. [socksdeck]

* Improve performance by removing nginx sni proxy. [socksdeck]

* Fix links. [socksdeck]

* Merge branch 'main' of github.com:socksdeck/socksdeck-config. [socksdeck]

* Update README.md. [SocksDeck]

* Update README.md. [SocksDeck]

* Add CDN and normal links. [socksdeck]

* Update socksdeck proxy lonk. [socksdeck]

* Update links. [socksdeck]

* Update ss fake tls link. [socksdeck]

* Add restart. [socksdeck]

* Merge pull request #15 from socksdeck/v3. [SocksDeck]

  add status

* Add status. [socksdeck]

* Merge pull request #14 from socksdeck/v3. [SocksDeck]

* Add button for all links. [socksdeck]

* Add xray multi-config with verified configs. [socksdeck]

* Fix bug. [socksdeck]

* Add xray multi protocol. [socksdeck]

* Add xray. [SocksDeck]

* Fix typo. [SocksDeck]

* Update reverse log. [SocksDeck]

* Fix log-path after change domain. [SocksDeck]

* Fix problem with restarting socksdeck admin service. [SocksDeck]

* Update. [SocksDeck]

* Fix bug. [SocksDeck]

* Fix finishing script. [SocksDeck]

* Update. [SocksDeck]

* Fix scroll to end. [SocksDeck]

* Fix update log. [SocksDeck]

* Add x frame for log. [SocksDeck]

* Fix auto referesh logs. [SocksDeck]

* Update. [SocksDeck]

* Fix typo. [SocksDeck]

* Add log frame. [SocksDeck]

* Fix install. [SocksDeck]

* Fix bug. [SocksDeck]

* Fix reinstall link. [SocksDeck]

* Add apply_config. [SocksDeck]

* Fix config. [SocksDeck]

* Fix bug. [SocksDeck]

* Update to os.system. [SocksDeck]

* Update update. [SocksDeck]

* Disable cache in logs. [SocksDeck]

* Fix typo. [SocksDeck]

* Change install run stracture. [SocksDeck]

* Add complete logs, add uninstall services. [SocksDeck]

* Adding log. [SocksDeck]

* Adding update from ui, and view log. [SocksDeck]

* Merge branch 'main' of https://github.com/socksdeck/socksdeck-config into main. [SocksDeck]

* Update README.md. [SocksDeck]

* Update README.md. [SocksDeck]

* Update user page. [SocksDeck]

* Adding speed test in client page. [SocksDeck]

* Add speedtest. [SocksDeck]

* Add speed test. [SocksDeck]

* Update README.md. [SocksDeck]

* Update index.tpl. [SocksDeck]

* Update run.sh. [SocksDeck]

* Update config.json.template. [SocksDeck]

* Update index.html. [SocksDeck]

* Update index.html. [SocksDeck]

* Update install.sh. [SocksDeck]

* Fix bug in clash link. [SocksDeck]

* Update index.tpl. [SocksDeck]

* Update index.tpl. [SocksDeck]

* Update index.tpl. [SocksDeck]

* Update admin_ui.py. [SocksDeck]

* Update simple_web.py.template. [SocksDeck]

* Update run.sh. [SocksDeck]

* Update run.sh. [SocksDeck]

* Update config.tpl. [SocksDeck]

* Update result.tpl. [SocksDeck]

* Update admin_ui.py. [SocksDeck]

* Update blocked-sites.yml. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update install.sh. [SocksDeck]

* Rename run.py to run.sh. [SocksDeck]

* Update simple_web.py.template. [SocksDeck]

* Update README.md. [SocksDeck]

* Upgrade nginx max connection. [SocksDeck]

* Fix bug. [SocksDeck]

* Fix typo. [SocksDeck]

* Fix bool val. [SocksDeck]

* Fix admin ui not wokring. [SocksDeck]

* Update. [SocksDeck]

* Fix trojan installation. [SocksDeck]

* Fix bug. [SocksDeck]

* Fix typo. [SocksDeck]

* Fix bug. [SocksDeck]

* Fix bug. [SocksDeck]

* Fix bug. [SocksDeck]

* Add temporary link description. [SocksDeck]

* Update. [SocksDeck]

* Update admin ui. [SocksDeck]

* Update admin. [SocksDeck]

* Fix checkbox. [SocksDeck]

* Update ltr. [SocksDeck]

* Update. [SocksDeck]

* Update. [SocksDeck]

* Fix path. [SocksDeck]

* Admin. [SocksDeck]

* Fix bug. [SocksDeck]

* Fix config reader. [SocksDeck]

* Fix bug. [SocksDeck]

* Add admin ui. [SocksDeck]

* Fix. [SocksDeck]

* Update wget. [SocksDeck]

* Reload daemon. [SocksDeck]

* Update yes. [SocksDeck]

* Update go installation. [SocksDeck]

* Update go version. [SocksDeck]

* Disable blacklist localhost ip. [SocksDeck]

* Add apt update. [SocksDeck]

* Add different setup of telegram proxy. [SocksDeck]

* Fix bugs in MTProxy. [SocksDeck]

* Fix domain name. [SocksDeck]

* Update to gcc10 for mtproxy. [SocksDeck]

* Fix bug. [SocksDeck]

* Speed up mtproxy. [SocksDeck]

* Update telegram proxy. [SocksDeck]

* Fix bug in disable log. [SocksDeck]

* Update arvan ip list. [SocksDeck]

* Fix permission. [SocksDeck]

* Update android link. [SocksDeck]

* Disable need restart message. [SocksDeck]

* Add update script. [SocksDeck]

* Add update script. [SocksDeck]

* Fix update. [SocksDeck]

* Update telegram proxy for higher performance. [SocksDeck]

* Fix using existing vcn. [SocksDeck]

* Update. [SocksDeck]

* Use existing vcn. [SocksDeck]

* Use existing network if exist. [SocksDeck]

* Update to socksdeck proxy application. [SocksDeck]

* Fix bug. [SocksDeck]

* Update. [SocksDeck]

* Change  ip. [SocksDeck]

* به روز رسانی نصب. [SocksDeck]

* به روز رسانی. [SocksDeck]

* Update web. [SocksDeck]

* Update. [SocksDeck]

* Update. [SocksDeck]

* Update. [SocksDeck]

* Fix bug. [SocksDeck]

* Update. [SocksDeck]

* Nginx. [SocksDeck]

* Update. [SocksDeck]

* Add setup ui. [SocksDeck]

* Update clash link with name. [SocksDeck]

* Force global mode in clash all. [SocksDeck]

* Add sslip alternative. [SocksDeck]

* Update. [SocksDeck]

* Update ui. [SocksDeck]

* Update ui. [SocksDeck]

* Update. [SocksDeck]

* Update ui. [SocksDeck]

* Update ui. [SocksDeck]

* Add popper. [SocksDeck]

* Add comment. [SocksDeck]

* Disable ipv6 by default. [SocksDeck]

* Disable ipv6 to avoid issues. [SocksDeck]

* Avoid duplicate iptable rules. [SocksDeck]

* Override if exist. [SocksDeck]

* Show read configs. [SocksDeck]

* Reload all daemon. [SocksDeck]

* Add trojan link. [SocksDeck]

* Add trojan to clash configs. [SocksDeck]

* Change ports. [SocksDeck]

* Fix trojan-go. [SocksDeck]

* Add support for trojan. [SocksDeck]

* Fix ios client. [SocksDeck]

* Merge pull request #7 from grimpenmire/main. [SocksDeck]

  Add trojan-go support

* Add trojan-go support. [Grimpen Mire]

* Change url provider to sslip.io. [SocksDeck]

* Update clash. [SocksDeck]

* Update. [SocksDeck]

* Update readme. [SocksDeck]

* Add vultr. [SocksDeck]

* Update. [SocksDeck]

* Firewall fix dns response. [SocksDeck]

* Update firewall. [SocksDeck]

* Update. [SocksDeck]

* Update. [SocksDeck]

* Add description for hetzner and oracle. [SocksDeck]

* Update readme. [SocksDeck]

* Bash. [SocksDeck]

* Update permission. [SocksDeck]

* Update. [SocksDeck]

* Update. [SocksDeck]

* Set timezone to tehran. [SocksDeck]

* Update cron. [SocksDeck]

* Fix typo. [SocksDeck]

* Add noninteractive mode. [SocksDeck]

* Fix typo. [SocksDeck]

* Update cron. [SocksDeck]

* Fix bug. [SocksDeck]

* If update. [SocksDeck]

* Remoe update. [SocksDeck]

* Fix bug. [SocksDeck]

* Add proxy link for two hour to the default site. [SocksDeck]

* Update. [SocksDeck]

* Add url link. [SocksDeck]

* Add temporary url to get proxy link. [SocksDeck]

* Add auto update. [SocksDeck]

* Add auto update script. [SocksDeck]

* Update white space. [SocksDeck]

* Add high performance boot volume. [SocksDeck]

* Update. [SocksDeck]

* Make iptables rules permanent. [SocksDeck]

* Add one click setup for oracle. [SocksDeck]

* Add oracle deploy button. [SocksDeck]

* Upfate. [SocksDeck]

* Add enable firewall. [SocksDeck]

* Update. [SocksDeck]

* Remove domain need. [SocksDeck]

* Fully automated setup. [SocksDeck]

* Support arm64. [SocksDeck]

* Update README. [SocksDeck]

* Add arm support for v2ray. [SocksDeck]

* Update. [SocksDeck]

* Update. [SocksDeck]

* Fix bugs. [SocksDeck]

* Fix not exist log. [SocksDeck]

* Fix typo. [SocksDeck]

* Add today, relative date, range. [SocksDeck]

* Add per hour information also. [SocksDeck]

* Update. [SocksDeck]

* Update help image. [SocksDeck]

* Update. [SocksDeck]

* Update. [SocksDeck]

* Fix appr. [SocksDeck]

* Add link to the help page. [SocksDeck]

* Remove not needed redirect. [SocksDeck]

* Fix bug. [SocksDeck]

* Fix bug. [SocksDeck]

* Remove not needed share links. [SocksDeck]

* Update redirect. [SocksDeck]

* Update applications download links. [SocksDeck]

* Add update instruction. [SocksDeck]

* Remove help/index.html at the end of help page. [SocksDeck]

* Update. [SocksDeck]

* Update web. [SocksDeck]

* Update. [SocksDeck]

* Update. [SocksDeck]

* Update. [SocksDeck]

* Update qr code. [SocksDeck]

* Update qrcode. [SocksDeck]

* Update qrcode. [SocksDeck]

* Update qrcode. [SocksDeck]

* Fix qrcode. [SocksDeck]

* Fix qrcode. [SocksDeck]

* Change color. [SocksDeck]

* Add qr code. [SocksDeck]

* Add qrcode. [SocksDeck]

* Add qrcode. [SocksDeck]

* Add share link for clash links. [SocksDeck]

* Update custom aggregator. [SocksDeck]

* Update. [SocksDeck]

* Update. [SocksDeck]

* Update. [SocksDeck]

* Add default env variable to simplify update. [SocksDeck]

* Add full log. [SocksDeck]

* Update log to folder layout. [SocksDeck]

* Update comment for cdn_name. [SocksDeck]

* Get realip behind cdn. [SocksDeck]

* Upsate. [SocksDeck]

* Update. [SocksDeck]

* Update users. [SocksDeck]

* Add env. [SocksDeck]

* Update. [SocksDeck]

* Update users. [SocksDeck]

* Update user info. [SocksDeck]

* Fix aggregating users. [SocksDeck]

* Add json out. [SocksDeck]

* Fix unique visitors. [SocksDeck]

* Update readme. [SocksDeck]

* Fix bug in vmess. [SocksDeck]

* Update cron. [SocksDeck]

* Fix cron bug. [SocksDeck]

* Remove bandwith since is not correct. [SocksDeck]

* Update. [SocksDeck]

* Fix bugs in users add unique visitors. [SocksDeck]

* Fix bug. [SocksDeck]

* Add monitoring. [SocksDeck]

* Add update if installed. [SocksDeck]

* Fix bug in vmess link for ios. [SocksDeck]

* Merge pull request #5 from h4mid007/patch-1. [SocksDeck]

  Update index.html

* Update index.html. [Hamidreza]

  fixing wrong uuid in vmess link (f1f1b4c7-33e7-be38-4903-70d4bdf65539)

* Fix vmess issue. [SocksDeck]

* Fix semi. [SocksDeck]

* Update readme. [SocksDeck]

* Fix comment bug. [SocksDeck]

* Update ss azure template. [SocksDeck]

* Fix azure vm. [SocksDeck]

* Add parameter support in download_install.sh. [SocksDeck]

* Fix ss custom domain. [SocksDeck]

* Add description for env file. [SocksDeck]

* REMOVE CLOUD_PROVIDER VARIABLE since it is useless at this time. [SocksDeck]

* Fix error. [SocksDeck]

* Update redirect. [SocksDeck]

* Add redirect link. [SocksDeck]

* Use local html and clash files. [SocksDeck]

* Kill nginx before certbot. [SocksDeck]

* Update. [SocksDeck]

* Fix bug. [SocksDeck]

* Update. [SocksDeck]

* Fix bug. [SocksDeck]

* Fix bug. [SocksDeck]

* Fix bug. [SocksDeck]

* Fix bug. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update README.md. [SocksDeck]

* Merge pull request #4 from socksdeck/v2. [SocksDeck]

  V2

* Merge branch 'v2' of https://github.com/socksdeck/socksdeck-config into v2. [SocksDeck]

* Update README.md. [SocksDeck]

* Update readme. [SocksDeck]

* Update readme. [SocksDeck]

* Update readme. [SocksDeck]

* Update readme. [SocksDeck]

* Update readme. [SocksDeck]

* Update. [SocksDeck]

* Change all to template. [SocksDeck]

* Update readme. [SocksDeck]

* Force sudo. [SocksDeck]

* Update. [SocksDeck]

* Fix bug. [SocksDeck]

* Update. [SocksDeck]

* Add new version. [SocksDeck]

* Add webpage to local repository. [SocksDeck]

* Merge pull request #2 from grimpenmire/main. [SocksDeck]

  Fix upstream github url for clash

* Fix upstream github url for clash. [Grimpen Mire]

* Update only_iran.yml. [SocksDeck]

* Update only_iran.yml. [SocksDeck]

* Create only_iran.yml. [SocksDeck]

* Update all.yml. [SocksDeck]

* Update lite-meta.yml. [SocksDeck]

* Update normal.yml. [SocksDeck]

* Update web.conf. [SocksDeck]

* Update sni-proxy.conf. [SocksDeck]

* Update config.json. [SocksDeck]

* Update common.conf. [SocksDeck]

* Update common.conf. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update all.yml. [SocksDeck]

* Update all.yml. [SocksDeck]

* Update web.conf. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update all.yml. [SocksDeck]

* Update all.yml. [SocksDeck]

* Update normal.yml. [SocksDeck]

* Update lite-meta.yml. [SocksDeck]

* Update lite.yml. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update replace.conf. [SocksDeck]

* Update config.json. [SocksDeck]

* Update install.sh. [SocksDeck]

* Create config.json. [SocksDeck]

* Create install.sh. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update README.md. [SocksDeck]

* Update README.md. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update install.sh. [SocksDeck]

* Delete google-bbr.sh. [SocksDeck]

* Delete shadowsocks-telegram directory. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update sni-proxy.conf. [SocksDeck]

* Update install.sh. [SocksDeck]

* Create signal.conf. [SocksDeck]

* Update common.conf. [SocksDeck]

* Update common.conf. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update ss-faketls.service. [SocksDeck]

* Update config-v2ray.json. [SocksDeck]

* Update ss-v2ray.service. [SocksDeck]

* Update install.sh. [SocksDeck]

* Delete setup-ss.sh. [SocksDeck]

* Delete nginx-web.conf. [SocksDeck]

* Delete nginx-sni-proxy.conf. [SocksDeck]

* Delete sysctl.conf. [SocksDeck]

* Update sni-proxy.conf. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update ss-azure-template.json. [SocksDeck]

* Update telegram-vm-azure-template.json. [SocksDeck]

* Update mtproxy.service. [SocksDeck]

* Create install.sh. [SocksDeck]

* Update install.sh. [SocksDeck]

* Update install.sh. [SocksDeck]

* Create google-bbr.sh. [SocksDeck]

* Create sysctl.conf. [SocksDeck]

* Create install.sh. [SocksDeck]

* Create install.sh. [SocksDeck]

* Update install.sh. [SocksDeck]

* Create install.sh. [SocksDeck]

* Update common.conf. [SocksDeck]

* Update web.conf. [SocksDeck]

* Create replace.conf. [SocksDeck]

* Create sni-proxy.conf. [SocksDeck]

* Create web.conf. [SocksDeck]

* Create common.conf. [SocksDeck]

* Create install.sh. [SocksDeck]

* Update nginx-web.conf. [SocksDeck]

* Update normal.yml. [SocksDeck]

* Update all.yml. [SocksDeck]

* Update lite-meta.yml. [SocksDeck]

* Update normal.yml. [SocksDeck]

* Update lite.yml. [SocksDeck]

* Update lite-meta.yml. [SocksDeck]

* Update all.yml. [SocksDeck]

* Update normal.yml. [SocksDeck]

* Update lite-meta.yml. [SocksDeck]

* Update blocked-sites.yml. [SocksDeck]

* Update tmp-blocked-sites.yml. [SocksDeck]

* Update tmp-blocked-sites.yml. [SocksDeck]

* Update tmp-blocked-sites.yml. [SocksDeck]

* Update tmp-blocked-sites.yml. [SocksDeck]

* Update tmp-blocked-sites.yml. [SocksDeck]

* Delete tmp-blocked-sites.yml. [SocksDeck]

* Delete open-sites.yml. [SocksDeck]

* Delete iran-sites.yml. [SocksDeck]

* Delete blocked-sites.yml. [SocksDeck]

* Delete ads-sites.yml. [SocksDeck]

* Update open-sites.yml. [SocksDeck]

* Update normal.yml. [SocksDeck]

* Update all.yml. [SocksDeck]

* Update lite-meta.yml. [SocksDeck]

* Create tmp-blocked-sites.yml. [SocksDeck]

* Create ads-sites.yml. [SocksDeck]

* Create blocked-sites.yml. [SocksDeck]

* Create iran-sites.yml. [SocksDeck]

* Create open-sites.yml. [SocksDeck]

* Update lite-meta.yml. [SocksDeck]

* Update iran-sites.yml. [SocksDeck]

* Update lite-meta.yml. [SocksDeck]

* Update all.yml. [SocksDeck]

* Update lite-meta.yml. [SocksDeck]

* Update normal.yml. [SocksDeck]

* Create ads-sites.yml. [SocksDeck]

* Update normal.yml. [SocksDeck]

* Update lite-meta.yml. [SocksDeck]

* Update open-sites.yml. [SocksDeck]

* Update tmp-blocked-sites.yml. [SocksDeck]

* Update tmp-blocked-sites.yml. [SocksDeck]

* Update tmp-blocked-sites.yml. [SocksDeck]

* Update tmp-blocked-sites.yml. [SocksDeck]

* Update tmp-blocked-sites.yml. [SocksDeck]

* Update tmp-blocked-sites.yml. [SocksDeck]

* Update open-sites.yml. [SocksDeck]

* Create blocked-sites.yml. [SocksDeck]

* Create open-sites.yml. [SocksDeck]

* Create tmp-blocked-sites.yml. [SocksDeck]

* Update all.yml. [SocksDeck]

* Update lite.yml. [SocksDeck]

* Update lite-meta.yml. [SocksDeck]

* Update normal.yml. [SocksDeck]

* Update lite-meta.yml. [SocksDeck]

* Update normal.yml. [SocksDeck]

* Update all.yml. [SocksDeck]

* Update normal.yml. [SocksDeck]

* Update lite.yml. [SocksDeck]

* Update lite.yml. [SocksDeck]

* Update normal.yml. [SocksDeck]

* Update all.yml. [SocksDeck]

* Create lite-meta.yml. [SocksDeck]

* Update all.yml. [SocksDeck]

* Update normal.yml. [SocksDeck]

* Update nginx-web.conf. [SocksDeck]

* Update config-v2ray.json. [SocksDeck]

* Update setup-ss.sh. [SocksDeck]

* Create sysctl.conf. [SocksDeck]

* Update setup-ss.sh. [SocksDeck]

* Update setup_telegram.sh. [SocksDeck]

* Update setup_telegram.sh. [SocksDeck]

* Update setup-ss.sh. [SocksDeck]

* Create .gitkeep. [SocksDeck]

* Update lite.yml. [SocksDeck]

* Update all.yml. [SocksDeck]

* Update lite.yml. [SocksDeck]

* Update normal.yml. [SocksDeck]

* Update all.yml. [SocksDeck]

* Update normal.yml. [SocksDeck]

* Update normal.yml. [SocksDeck]

* Update ss-azure-template.json. [SocksDeck]

* Update setup-ss-tg.sh. [SocksDeck]

* Update telegram-vm-azure-template.json. [SocksDeck]

* Update setup_telegram.sh. [SocksDeck]

* Update setup-ss-tg.sh. [SocksDeck]

* Create setup-ss-tg.sh. [SocksDeck]

* Update setup_gost.sh. [SocksDeck]

* Update setup-ss.sh. [SocksDeck]

* Update ss-azure-template.json. [SocksDeck]

* Update ss-azure-template.json. [SocksDeck]

* Update README.md. [SocksDeck]

* Create ss-azure-template.json. [SocksDeck]

* Update nginx-sni-proxy.conf. [SocksDeck]

* Update setup-ss.sh. [SocksDeck]

* Update nginx-web.conf. [SocksDeck]

* Update config-faketls.json. [SocksDeck]

* Update config-v2ray.json. [SocksDeck]

* Update nginx-sni-proxy.conf. [SocksDeck]

* Update nginx-web.conf. [SocksDeck]

* Create setup-ss.sh. [SocksDeck]

* Create ss-faketls.service. [SocksDeck]

* Create ss-v2ray.service. [SocksDeck]

* Update config-v2ray.json. [SocksDeck]

* Create nginx-sni-proxy.conf. [SocksDeck]

* Create nginx-web.conf. [SocksDeck]

* Create config-faketls.json. [SocksDeck]

* Delete config-ss-faketls.json. [SocksDeck]

* Create config-ss-faketls.json. [SocksDeck]

* Create config-v2ray.json. [SocksDeck]

* Update nginx.conf. [SocksDeck]

* Update setup_gost.sh. [SocksDeck]

* Update nginx.conf. [SocksDeck]

* Update nginx.conf. [SocksDeck]

* Update nginx.conf. [SocksDeck]

* Update nginx.conf. [SocksDeck]

* Update nginx-sni-proxy.conf. [SocksDeck]

* Update nginx.conf. [SocksDeck]

* Update lite.yml. [SocksDeck]

* Create nginx-sni-proxy.conf. [SocksDeck]

* Update nginx.conf. [SocksDeck]

* Update all.yml. [SocksDeck]

* Update all.yml. [SocksDeck]

* Update lite.yml. [SocksDeck]

* Update lite.yml. [SocksDeck]

* Update setup_telegram.sh. [SocksDeck]

* Update setup_gost.sh. [SocksDeck]

* Add TCP congestion control algorithm for speed up. [SocksDeck]

* Create google-bbr.sh. [SocksDeck]

* Update telegram-vm-azure-template.json. [SocksDeck]

* Update telegram-vm-azure-template.json. [SocksDeck]

* Update gost-vm-azure-template.json. [SocksDeck]

* Update gost-vm-azure-template.json. [SocksDeck]

* Update normal.yml. [SocksDeck]

* Update lite.yml. [SocksDeck]

* Update all.yml. [SocksDeck]

* Update nginx.conf. [SocksDeck]

* Update setup_gost.sh. [SocksDeck]

* Update telegram-vm-azure-template.json. [SocksDeck]

* Update gost-vm-azure-template.json. [SocksDeck]

* Update gost-vm-azure-template.json. [SocksDeck]

* Update gost-vm-azure-template.json. [SocksDeck]

* Update gost-vm-azure-template.json. [SocksDeck]

* Update setup_gost.sh. [SocksDeck]

* Update README.md. [SocksDeck]

* Update setup_gost.sh. [SocksDeck]

* Update setup_gost.sh. [SocksDeck]

* Update gost-vm-azure-template.json. [SocksDeck]

* Organizing folders. [socksdeck]

* Update telegram-vm-azure-template.json. [SocksDeck]

* Update gost-vm-azure-template.json. [SocksDeck]

* Update gost-vm-azure-template.json. [SocksDeck]

* Create gost-vm-azure-template.json. [SocksDeck]

* Update clash_url.py. [SocksDeck]

* Update setup_gost.sh. [SocksDeck]

* Create setup_gost.sh. [SocksDeck]

* Create gost.service. [SocksDeck]

* Update telegram-vm-azure-template.json. [SocksDeck]

* Update telegram-vm-azure-template.json. [SocksDeck]

* Update telegram-vm-azure-template.json. [SocksDeck]

* Update telegram-vm-azure-template.json. [SocksDeck]

* Update setup_telegram.sh. [SocksDeck]

* Update README.md. [SocksDeck]

* Create setup_telegram.sh. [SocksDeck]

* Update README.md. [SocksDeck]

* Update telegram-vm-azure-template.json. [SocksDeck]

* Create test.json. [SocksDeck]

* Update README.md. [SocksDeck]

* Update README.md. [SocksDeck]

* Create telegram-vm-azure-template.json. [SocksDeck]

* Update clash_url.py. [SocksDeck]

* Update gost-systemd.service. [SocksDeck]

* Update clash.yml. [SocksDeck]

* Update gost-systemd.service. [SocksDeck]

* Update gost-systemd.service. [SocksDeck]

* Update clash_url.py. [socksdeck]

* Update clash_url.py. [socksdeck]

* Update clash_url.py. [socksdeck]

* Update gost-systemd.service. [socksdeck]

* Create clash_url.service. [socksdeck]

* Create clash_url.py. [socksdeck]

* Create clash.yml. [socksdeck]

* Update gost-systemd.service. [socksdeck]

* Create mtproto-cloud-init.yml. [socksdeck]

* Create mtproxy.service. [socksdeck]

* Update gost-systemd.service. [socksdeck]

* Update gost-cloud-init.yml. [socksdeck]

* Create gost-cloud-init.yml. [socksdeck]

* Create gost. [socksdeck]

* Update gost-systemd.service. [socksdeck]

* Create gost-systemd.service. [socksdeck]

* Update mtproto.yml. [socksdeck]

* Create mtproto.yml. [socksdeck]

* Initial commit. [socksdeck]


