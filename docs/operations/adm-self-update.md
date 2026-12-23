# SocksDeck VPS ADM updates

## Installed commands

The standalone VPS installer installs two root-owned commands:

- `sudo socksdeck-adm` — interactive ADM menu.
- `sudo socksdeck-update` — update the control-plane API and web panel from the latest stable GitHub Release.

The ADM menu includes status, update, logs and restart operations. Updating the ADM replaces the API and its `wwwroot` panel assets together, so the browser panel is served by the same release as the backend.

## Release contract

A stable release is published from a version tag (`vX.Y.Z`) after the local release builder has packaged the control plane and agents and the release acceptance checks have passed. It must contain:

- `SocksDeck-ControlPlane-linux-x64.tar.gz`
- `SocksDeck-ControlPlane-linux-arm64.tar.gz`
- `SocksDeck-Agent-linux-x64.tar.gz` and `SocksDeck-Agent-linux-arm64.tar.gz`
- `SocksDeck-Agent-win-x64.zip` and `SocksDeck-Agent-win-arm64.zip`
- `SHA256SUMS.txt` (covers the control-plane and all agent bundles)

The updater chooses the package for the host architecture and verifies its SHA-256 checksum before extracting it. It rejects draft/prerelease releases and incomplete packages.

## Update transaction

1. Acquire an exclusive update lock.
2. Download release metadata and package over HTTPS.
3. Verify the release asset checksum.
4. Validate API binary, panel assets and database migration directory.
5. Back up the installed application and PostgreSQL database.
6. Apply only migrations newer than the recorded schema version, in a PostgreSQL transaction.
7. Stop the API, stage the new package and switch the installation directory.
8. Restart the API and require `/health/ready` to pass.
9. If activation or readiness fails, restore the previous application directory and restart it.

The updater does not overwrite `/etc/socksdeck/control-plane.env`, PostgreSQL data, Data Protection keys, Caddy configuration, proxy credentials, or node/engine configuration. Database migrations are forward-only; each new migration must be backward-compatible with the immediately preceding application release. A database dump is retained in `/var/backups/socksdeck` for manual recovery.

## Version state

- Installed release tag: `/var/lib/socksdeck-updater/current-version`.
- Applied schema version: `/var/lib/socksdeck-updater/schema-version`.
- Application and database backups: `/var/backups/socksdeck`.

Older installations without a schema marker are treated as schema version `013`, matching the Stage 2D standalone installer. New installations apply migration 014 and initialize the marker at `014`.

## Operational checks

Before promoting a tag:

- Run shell syntax and installer contract tests.
- Verify both Linux architecture packages.
- Confirm the release contains both packages and the checksum manifest.
- Test update success on a disposable VPS.
- Test failed download, invalid checksum, failed migration, failed service start and failed health-check rollback.
- Confirm the panel static assets and API report the same release version.

Do not publish a stable tag until the local package build, platform test suites, a clean installation and an update/rollback rehearsal have passed. The updater intentionally has no "update from arbitrary branch/commit" mode; production servers consume stable, checksummed releases only.
