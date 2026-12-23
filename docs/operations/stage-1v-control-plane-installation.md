# Stage 1V — Linux control-plane installation

## What is installed

The control-plane release contains the self-contained ASP.NET Core API and its static web panel. The Linux installer creates a dedicated non-login service account, installs the published files, stores the operator-supplied environment file and PostgreSQL CA certificate with restricted permissions, and enables a hardened systemd unit. It does not start the service.

## Required configuration

Prepare an environment file outside the repository. Example (replace all example values):

```ini
SocksDeck__Database__ConnectionString="Host=db.example.test;Database=socksdeck;Username=socksdeck_api;Password=REPLACE_ME;Ssl Mode=VerifyFull;Root Certificate=/etc/socksdeck/postgres-ca.crt"
SocksDeck__Authentication__Authority=https://identity.example.test/
SocksDeck__Authentication__Audience=socksdeck-api
SocksDeck__Web__ClientId=socksdeck-panel
SocksDeck__Web__Scope="openid profile email api"
SocksDeck__Web__RedirectUri=https://panel.example.test/
```

The PostgreSQL server certificate must chain to the supplied root CA and include the database host in its SAN. Use a dedicated runtime database role with only the grants defined by the migrations. Do not use a PostgreSQL superuser for the API.

Register the web client with the OIDC provider as a public client using Authorization Code + PKCE (S256), the exact HTTPS redirect URI and an API audience accepted by the backend. No browser client secret is used.

## Install

After verifying the control-plane bundle and SHA-256 checksum, place the environment file outside the bundle and restrict it to the owner before installation:

```sh
chmod 0600 /secure/path/control-plane.env
sudo bash ./deploy/installer/linux/install-control-plane.sh \
  --payload . \
  --env-file /secure/path/control-plane.env \
  --postgres-root-cert /secure/path/postgres-root-ca.crt
```

The service is enabled but not started. Review the service and Caddy configuration first, then start with `sudo systemctl start socksdeck-api.service`.

## HTTPS ingress

The API binds to `127.0.0.1:5080` and must not be exposed directly. Review `deploy/caddy/socksdeck.Caddyfile.example`, replace the example hostname, add the site block to the existing Caddy configuration, verify DNS and then reload Caddy. The installer does not alter the existing Caddyfile, DNS, firewall or public listeners.

## Database provisioning and first owner

The API requires PostgreSQL with `Ssl Mode=VerifyFull`, a trusted root certificate, the ordered migrations and the restricted runtime role. This installer does not create databases, roles, tenants or OIDC users, and it does not run migrations automatically. Follow the database provisioning SQL and migration order in `database/provisioning` and `database/migrations` using a dedicated migration operator.

After registering the OIDC public client and applying the ordered migrations 001–014, create the first tenant owner using a PostgreSQL DBA/superuser connection (the tenant tables enforce RLS, so the restricted API runtime role cannot bootstrap itself):

```sh
psql "$SOCKSDECK_DBA_CONNECTION" \
  -v issuer='https://identity.example.test/' \
  -v subject='EXACT_OIDC_SUB_CLAIM' \
  -v tenant_slug='main' \
  -v tenant_display_name='SocksDeck Administration' \
  -f database/provisioning/002_bootstrap_initial_owner.example.sql
```

Use the exact `iss` and `sub` claim values from the administrator's validated ID/access token. The bootstrap script creates an owner only for an empty tenant, is safe to rerun for the same active owner, and refuses to add a new owner to a tenant that already has members. Never run it using the API runtime login.

## Uninstall

The default uninstaller removes the API service and binaries while preserving `/etc/socksdeck` (database connection settings and CA certificate). The explicit `--purge` option also removes those secrets and the dedicated service account.

## Current boundary

This installs the control-plane API and its web panel. It does not yet mean the product is production-ready: a real OIDC provider, PostgreSQL provisioning, initial tenant/owner bootstrap, Caddy HTTPS configuration and end-to-end remote agent enrollment must all be completed and tested. No VPS or DNS changes are performed by repository CI.
