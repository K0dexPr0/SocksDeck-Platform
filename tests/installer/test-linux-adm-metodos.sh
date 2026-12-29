#!/usr/bin/env bash
# Contract tests for the ADM "metodos" provisioning package and its VPS panel integration.
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "$0")/../.." && pwd)"
LIC="$ROOT/licencia"
MENU="$ROOT/deploy/installer/linux/socksdeck-adm-menu.sh"
INSTALLER="$ROOT/deploy/installer/linux/install-standalone.sh"
BOOTSTRAP="$ROOT/deploy/installer/linux/bootstrap-adm.sh"

# Syntax of every shell script shipped by the package and generators.
for f in \
  "$ROOT/crear-proyecto.sh" \
  "$ROOT/crear-metodos.sh" \
  "$LIC/install.sh" \
  "$BOOTSTRAP" \
  "$MENU" \
  "$INSTALLER" \
  "$LIC/lib"/*.sh \
  "$LIC/modules/metodos"/*.sh \
  "$LIC/panel/modules/metodos.sh" \
  "$LIC/panel/bin/adm" \
  "$LIC/server/bootstrap.sh"; do
  bash -n "$f"
done

# Package layout.
[ "$(find "$LIC/modules/metodos" -maxdepth 1 -name '*.sh' | wc -l | tr -d ' ')" -eq 18 ]
for f in \
  lib/met.sh etc/metodos.conf etc/operadores.tsv etc/cron.d/adm-met \
  docs/metodos.md panel/modules/metodos.sh install.sh schema.sql; do
  [ -f "$LIC/$f" ] || { echo "Missing metodos file: $f" >&2; exit 1; }
done

# Generators reproduce the committed package exactly.
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
bash "$ROOT/crear-proyecto.sh" "$TMP/proyecto" >/dev/null
[ -f "$TMP/proyecto/install.sh" ]
[ -f "$TMP/proyecto/schema.sql" ]
bash "$ROOT/crear-metodos.sh" "$TMP/proyecto" >/dev/null
[ -f "$TMP/proyecto/modules/metodos/00-deps.sh" ]
diff -r "$TMP/proyecto/modules/metodos" "$LIC/modules/metodos"
diff -r "$TMP/proyecto/etc" "$LIC/etc"
diff -q "$TMP/proyecto/lib/met.sh" "$LIC/lib/met.sh"
diff -q "$TMP/proyecto/docs/metodos.md" "$LIC/docs/metodos.md"
diff -q "$TMP/proyecto/panel/modules/metodos.sh" "$LIC/panel/modules/metodos.sh"
diff -q "$TMP/proyecto/install.sh" "$LIC/install.sh"
diff -q "$TMP/proyecto/schema.sql" "$LIC/schema.sql"
[ -s "$TMP/proyecto.tar.gz" ]
[ -s "$TMP/proyecto.tar.gz.sha256" ]
bash "$TMP/proyecto/install.sh" --help >/dev/null

# Functional fixes in the modules.
grep -Fq 'asegurar_stream' "$LIC/modules/metodos/30-sni-router.sh"
grep -Fq 'include /etc/nginx/stream.d/*.conf' "$LIC/modules/metodos/30-sni-router.sh"
grep -Fq '127.0.0.1:144' "$LIC/modules/metodos/40-dropbear.sh"
grep -Fq 'connect = 127.0.0.1:144' "$LIC/modules/metodos/50-stunnel.sh"
grep -Fq 'include /etc/squid/adm.conf' "$LIC/modules/metodos/60-squid.sh"
if grep -Eq '^include /etc/squid/adm\.conf$' "$LIC/modules/metodos/60-squid.sh"; then
  echo "Squid module still executes a bare include line." >&2
  exit 1
fi
grep -Fq -- '--estado)' "$LIC/modules/metodos/90-limites.sh"
grep -Fq 'install -d -m 755 /usr/local/etc/xray' "$LIC/modules/metodos/80-xray.sh"
grep -Fq -- '--ignore-failed-read' "$LIC/modules/metodos/93-backup.sh"

# Signed bootstrap and license-office fixes.
grep -Fq 'ADM_BOOTSTRAP_URL' "$BOOTSTRAP"
grep -Fq "printf '%s %s\\n' \"\$ADM_SIGNER\" \"\$ADM_PUBKEY\" > \"\$T/allowed\"" "$BOOTSTRAP"
if grep -Fq '&lt;' "$BOOTSTRAP" "$LIC/server/bootstrap.sh"; then
  echo "Bootstrap contains an HTML-escaped '<'." >&2
  exit 1
fi
grep -Fq "prepare('INSERT INTO nonces (n,at) VALUES (?,?)')->execute" "$LIC/server/public/index.php"
grep -Fq "DEFAULT (datetime('now'))" "$LIC/schema.sql"

# VPS ADM panel and installer integration.
grep -Fq '5) Métodos (aprovisionamiento VPS)' "$MENU"
grep -Fq '/root/adm/panel/modules/metodos.sh' "$MENU"
grep -Fq '/usr/local/bin/adm' "$LIC/install.sh"
grep -Fq '/etc/cron.d/adm-met' "$LIC/install.sh"
grep -Fq 'licencia/install.sh' "$INSTALLER"
grep -Fq 'adm_metodos=installed' "$INSTALLER"
grep -Fq 'adm_ssh_auto_menu_settings' "$MENU"
grep -Fq '9) %s' "$MENU"
grep -Fq 'socksdeck-ssh-menu enable' "$MENU"
grep -Fq 'socksdeck-ssh-menu disable' "$MENU"

echo "SocksDeck ADM metodos contract tests passed."
