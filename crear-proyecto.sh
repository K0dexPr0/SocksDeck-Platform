#!/usr/bin/env bash
# =============================================================================
# ADM · Constructor del proyecto
# Uso: bash crear-proyecto.sh [destino]
# Genera ./licencia/ completo + licencia.tar.gz + SHA256
# =============================================================================
set -Eeuo pipefail
umask 022

DEST="${1:-$PWD/licencia}"
TAR="$DEST.tar.gz"

[ -e "$DEST" ] && { echo "Ya existe $DEST — movelo o borralo."; exit 1; }
command -v tar >/dev/null && command -v sha256sum >/dev/null || { echo "Faltan tar/sha256sum"; exit 1; }

say() { printf '\033[38;2;45;212;232m▸\033[0m %s\n' "$*"; }
w() { mkdir -p "$(dirname "$1")"; cat > "$1"; }

say "creando árbol"
mkdir -p "$DEST"/{lib,keys,docs,server/{public,store},panel/{lib,bin,modules,systemd,db},.github/workflows}

# --- .gitignore ---------------------------------------------------------
w "$DEST/.gitignore" <<'EOF'
server/db.sqlite
server/db.sqlite-*
server/config.php
*.tar.gz
panel/db/*.json
EOF

# --- keys/allowed_signers -----------------------------------------------
w "$DEST/keys/allowed_signers" <<'EOF'
# Pegá acá tu clave PÚBLICA de firma, en una línea:
# adm-release@socksdeck-jdlc.online ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAI...
adm-release@socksdeck-jdlc.online ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIF0i+EXadshllS2NfgWqE+Okr1pX8F7yVcGqXMdpo2gz
EOF

# --- schema.sql ---------------------------------------------------------
w "$DEST/schema.sql" <<'SQLEOF'
-- Esquema inicial de la oficina de licencias ADM (SQLite)
CREATE TABLE IF NOT EXISTS keys (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    key TEXT NOT NULL UNIQUE,
    plan TEXT NOT NULL DEFAULT 'basic',
    slots INTEGER NOT NULL DEFAULT 1,
    expires TEXT,               -- YYYY-MM-DD (nullable = sin caducidad)
    revoked INTEGER NOT NULL DEFAULT 0,
    created TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE IF NOT EXISTS acts (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    key_id INTEGER NOT NULL,
    ip TEXT NOT NULL,
    last TEXT DEFAULT (datetime('now')),
    revoked INTEGER NOT NULL DEFAULT 0,
    UNIQUE(key_id, ip),
    FOREIGN KEY(key_id) REFERENCES keys(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS nonces (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    n TEXT NOT NULL UNIQUE,
    at INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS fails (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    ip TEXT NOT NULL UNIQUE,
    n INTEGER NOT NULL DEFAULT 1,
    until INTEGER NOT NULL DEFAULT 0
);
SQLEOF

# ---------------------------------------------------------------- lib -------
w "$DEST/lib/ui.sh" <<'OUTLIB'
#!/usr/bin/env bash
# UI con detección de capacidades. Nunca asume 78 columnas ni color.
UI_MODE="${ADM_MODE:-auto}"
UI_W=80; UI_STEPS=(); UI_ST=(); UI_DET=(); UI_T0=(); UI_DUR=()
UI_OK=0; UI_TOTAL=0

ui_detect() {
  local tty=0; [ -t 1 ] && tty=1
  case "$UI_MODE" in json|plain|line|frame) return 0 ;; esac
  if [ "$tty" -eq 0 ] || [ "${TERM:-dumb}" = dumb ] || [ -n "${ADM_PLAIN:-}" ]; then
    UI_MODE=plain; return 0
  fi
  local c; c=$(tput cols 2>/dev/null </dev/tty || echo 80)
  [[ "$c" =~ ^[0-9]+$ ]] && UI_W=$c
  (( UI_W >= 76 )) && UI_MODE=frame || UI_MODE=line
}
ui_init() {
  ui_detect
  if [ -z "${NO_COLOR:-}" ] && [ "$UI_MODE" != plain ] && [ "$UI_MODE" != json ] \
     && [ "$(tput colors 2>/dev/null </dev/tty || echo 0)" -ge 16 ]; then
    C_RST=$'\e[0m'; C_D=$'\e[1m'; C_P=$'\e[38;2;45;212;232m'
    C_OK=$'\e[38;2;63;224;168m'; C_W=$'\e[38;2;255;194;71m'; C_E=$'\e[38;2;255;95;109m'
    C_M=$'\e[38;2;111;125;156m'; C_T=$'\e[38;2;220;228;245m'
  else
    C_RST=; C_D=; C_P=; C_OK=; C_W=; C_E=; C_M=; C_T=
  fi
  [ "$UI_MODE" = plain ] && UI_W=0
  trap 'ui_restore' EXIT
  trap 'ui_restore; exit 130' INT TERM
  [ -t 1 ] && printf '\e[?25l'
}
ui_restore() { [ -t 1 ] && printf '\e[?25h\e[0m'; }
OUTLIB

# --------------------------------------------------------------- server ----
w "$DEST/server/public/index.php" <<'PHPEOF'
<?php
declare(strict_types=1);
const TTL = 90;               // ventana de reloj para la firma
const FAIL_MAX = 8;           // intentos antes del lock
const FAIL_WAIT = 900;        // segundos de lock
const TRUSTED = ['173.245.48.0/20','103.21.244.0/22']; // rangos de tu proxy

$DB = new PDO('sqlite:' . dirname(__DIR__) . '/db.sqlite');
$DB->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
$DB->exec('PRAGMA journal_mode=WAL');

$path = parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH) ?? '/';

function out(array $d, int $c = 200): never {
    http_response_code($c);
    header('Content-Type: application/json');
    header('Cache-Control: no-store');
    echo json_encode($d, JSON_UNESCAPED_SLASHES);
    exit;
}

function real_ip(): string {
    $peer = $_SERVER['REMOTE_ADDR'] ?? '';
    if (in_array($peer, TRUSTED, true) && !empty($_SERVER['HTTP_CF_CONNECTING_IP'])) {
        return $_SERVER['HTTP_CF_CONNECTING_IP'];
    }
    return $peer;
}

function hmac(string $key, string $act, string $ip, string $ts, string $nonce): string {
    return hash_hmac('sha256', "v1|$act|$ip|$ts|$nonce", $key);
}

// --- endpoints públicos -------------------------------------------------
if ($path === '/i') {
    header('Content-Type: text/plain; charset=utf-8');
    readfile(dirname(__DIR__) . '/bootstrap.sh');
    exit;
}
if ($path === '/v1/manifest' || $path === '/v1/manifest.sig') {
    $f = dirname(__DIR__) . '/store/' . basename($path);
    if (!is_file($f)) out(['ok' => false, 'error' => 'sin_release'], 503);
    header('Content-Type: text/plain');
    readfile($f);
    exit;
}
if (preg_match('#^/v1/blob/[A-Za-z0-9][A-Za-z0-9._-]*\.tgz$#', $path) === 1) {
    $f = dirname(__DIR__) . '/store/' . basename($path);
    if (!is_file($f)) out(['ok' => false, 'error' => 'sin_release'], 503);
    header('Content-Type: application/gzip');
    header('Content-Length: ' . filesize($f));
    header('Cache-Control: no-store');
    readfile($f);
    exit;
}

// --- autenticados -------------------------------------------------------
if ($_SERVER['REQUEST_METHOD'] !== 'POST') out(['ok' => false, 'error' => 'metodo'], 405);

$act   = str_replace('/v1/', '', $path);
$key   = strtoupper(trim($_POST['key']   ?? ''));
$ip    = trim($_POST['ip']    ?? '');
$ts    = trim($_POST['ts']    ?? '');
$nonce = trim($_POST['nonce'] ?? '');
$sig   = strtolower(trim($_POST['sig'] ?? ''));

if (!$key || !$ip || !$ts || !$nonce || !$sig) out(['ok' => false, 'error' => 'faltan_parametros'], 400);

// lock por IP
$f = $DB->prepare('SELECT * FROM fails WHERE ip = ?');
$f->execute([real_ip()]);
$fr = $f->fetch();
if ($fr && $fr['until'] > time()) out(['ok' => false, 'error' => 'locked', 'retry' => $fr['until'] - time()], 429);

$bump = function () use ($DB) {
    $ipr = real_ip();
    $DB->prepare('INSERT INTO fails (ip,n,until) VALUES (?,1,0)
                  ON CONFLICT(ip) DO UPDATE SET n = n + 1,
                  until = CASE WHEN n + 1 >= ? THEN ? ELSE until END')
        ->execute([$ipr, FAIL_MAX, time() + FAIL_WAIT]);
};

// antirreplay
if (abs(time() - (int)$ts) > TTL) out(['ok' => false, 'error' => 'ts'], 401);
$DB->exec('DELETE FROM nonces WHERE at < ' . (time() - 600));
try {
    $DB->prepare('INSERT INTO nonces (n,at) VALUES (?,?)')->execute([$nonce, time()]);
} catch (PDOException) { out(['ok' => false, 'error' => 'replay'], 401); }

$st = $DB->prepare('SELECT * FROM keys WHERE key = ?');
$st->execute([$key]);
$row = $st->fetch();
if (!$row) { $bump(); out(['ok' => false, 'error' => 'esa key no existe'], 404); }
if ($row['revoked']) out(['ok' => false, 'error' => 'revoked'], 403);
if ($row['expires'] && $row['expires'] < date('Y-m-d')) out(['ok' => false, 'error' => 'expired'], 403);

// la firma debe cerrar y la IP debe ser la real
if (!hash_equals(hmac($key, $act, $ip, $ts, $nonce), $sig)) { $bump(); out(['ok' => false, 'error' => 'firma'], 401); }
if ($ip !== real_ip()) out(['ok' => false, 'error' => 'ip_mismatch'], 409);

// --- acciones -----------------------------------------------------------
switch ($act) {
    case 'activate':
        $a = $DB->prepare('SELECT * FROM acts WHERE key_id = ? AND revoked = 0');
        $a->execute([$row['id']]);
        $used = $a->fetchAll();
        $mine = null;
        foreach ($used as $u) if ($u['ip'] === $ip) $mine = $u;
        if (!$mine && count($used) >= (int)$row['slots']) out(['ok' => false, 'error' => 'slots_full'], 409);
        $DB->prepare('INSERT INTO acts (key_id,ip) VALUES (?,?)
                      ON CONFLICT(key_id,ip) DO UPDATE SET last = datetime("now")')
            ->execute([$row['id'], $ip]);
        out(['ok' => true, 'plan' => $row['plan'], 'expires' => $row['expires']]);

    case 'heartbeat':
        $DB->prepare('UPDATE acts SET last = datetime("now") WHERE key_id = ? AND ip = ?')
           ->execute([$row['id'], $ip]);
        out(['ok' => true]);

    case 'deactivate':
        $DB->prepare('UPDATE acts SET revoked = 1 WHERE key_id = ? AND ip = ?')
           ->execute([$row['id'], $ip]);
        out(['ok' => true]);

    default:
        out(['ok' => false, 'error' => 'accion'], 404);
}
PHPEOF

# ---------------------------------------------------------------- panel ----
w "$DEST/panel/bin/adm" <<'BASHEOF'
#!/usr/bin/env bash
set -Eeuo pipefail
. /root/adm/lib/net.sh
ADM_API=$(sed -n 's/.*"api":"\([^"]*\)".*/\1/p' /root/.adm/estado.json 2>/dev/null || echo "https://api.socksdeck-jdlc.online/v1")
KEY=$(cat /root/.adm/key)
IP=$(net_ip) || exit 30

case "${1:---estado}" in
  --renovar)
    net_call heartbeat "$KEY" "$IP" /tmp/hb.json || exit 30
    lic_ok() { grep -q '"ok": *true' "$1"; }
    lic_ok /tmp/hb.json && date -u +%FT%TZ > /root/.adm/ultimo-hb
    ;;
  --liberar)
    net_call deactivate "$KEY" "$IP" /tmp/hb.json || exit 30
    ;;
  --estado)
    printf 'key  : %s\nip   : %s\nhb   : %s\n' "$KEY" "$IP" "$(cat /root/.adm/ultimo-hb 2>/dev/null || echo nunca)"
    ;;
esac
BASHEOF
chmod +x "$DEST/panel/bin/adm"

# ------------------------------------------------------------- install.sh ---
w "$DEST/install.sh" <<'INSTALL_EOF'
#!/usr/bin/env bash
# =============================================================================
# ADM · install.sh — instalador del proyecto (oficina de licencias + panel + métodos)
# Uso: sudo bash install.sh [--key KEY] [--api URL]
# =============================================================================
set -Eeuo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
KEY=""
API="${ADM_API:-https://api.socksdeck-jdlc.online/v1}"

usage() {
  cat <<'EOF'
ADM SocksDeck install

Usage:
  sudo bash install.sh [--key KEY] [--api URL]

Options:
  --key KEY   ADM license key to store in /root/.adm/key.
              Format: ADM-XXXX-XXXX-XXXX (each X is A-Z or 0-9).
              Generate a real key with: bash licencia/new-key.sh
  --api URL   License office API base URL (default https://api.socksdeck-jdlc.online/v1)
  --help      Show this help
EOF
}

while (($#)); do
  case "$1" in
    --key) [[ $# -ge 2 ]] || { echo "falta valor para --key" >&2; exit 64; }; KEY="$2"; shift 2 ;;
    --api) [[ $# -ge 2 ]] || { echo "falta valor para --api" >&2; exit 64; }; API="$2"; shift 2 ;;
    --help|-h) usage; exit 0 ;;
    *) echo "argumento desconocido: $1" >&2; exit 64 ;;
  esac
done

[[ "$(id -u)" -eq 0 ]] || { echo "root requerido" >&2; exit 20; }

# 1) Estado de licencia
install -d -o root -g root -m 0700 /root/.adm
if [[ -n "$KEY" ]]; then
  printf '%s\n' "$KEY" > /root/.adm/key
  chmod 0600 /root/.adm/key
  printf '{"api":"%s","key":"%s","aplicada":"%s"}\n' \
    "$API" "$KEY" "$(date -u +%FT%TZ)" > /root/.adm/estado.json
  chmod 0600 /root/.adm/estado.json
fi

# 2) Árbol ADM en /root/adm
install -d -o root -g root -m 0700 /root/adm
for d in lib etc modules panel; do
  if [[ -e "$SCRIPT_DIR/$d" ]]; then cp -a "$SCRIPT_DIR/$d" /root/adm/; fi
done
install -d -o root -g root -m 0755 /etc/adm /var/log/adm
install -d -o root -g root -m 0700 /root/adm/estado

# 3) El menú del panel referencia modules/metodos relativo a panel/
if [[ -d /root/adm/modules/metodos && ! -e /root/adm/panel/modules/metodos ]]; then
  install -d -m 755 /root/adm/panel/modules
  cp -a /root/adm/modules/metodos /root/adm/panel/modules/
fi

# 4) Permisos de ejecución
chmod +x /root/adm/lib/*.sh 2>/dev/null || true
chmod +x /root/adm/modules/metodos/*.sh 2>/dev/null || true
chmod +x /root/adm/panel/modules/*.sh 2>/dev/null || true
chmod +x /root/adm/panel/bin/adm 2>/dev/null || true

# 5) Lanzador global adm
cat > /usr/local/bin/adm <<'EOF'
#!/usr/bin/env bash
exec bash /root/adm/panel/modules/metodos.sh
EOF
chmod 0755 /usr/local/bin/adm

# 6) Cron de los módulos de métodos (si existen)
if [[ -d /root/adm/modules/metodos ]]; then
  if [[ -f /root/adm/etc/cron.d/adm-met ]]; then
    install -D -m 0644 /root/adm/etc/cron.d/adm-met /etc/cron.d/adm-met
  else
    cat > /etc/cron.d/adm-met <<'EOF'
*/5 * * * * root bash /root/adm/modules/metodos/92-monitor.sh >/dev/null 2>&1
30 4 * * *  root bash /root/adm/modules/metodos/91-vencimientos.sh >/dev/null 2>&1
0 */6 * * * root bash /root/adm/modules/metodos/96-rotacion.sh >/dev/null 2>&1
0 3 * * *   root bash /root/adm/modules/metodos/93-backup.sh >/dev/null 2>&1
EOF
    chmod 0644 /etc/cron.d/adm-met
  fi
fi

echo "status=installed"
echo "adm_dir=/root/adm"
echo "panel_module=/root/adm/panel/modules/metodos.sh"
echo "license_api=$API"
if [[ -n "$KEY" ]]; then echo "license_key=stored"; else echo "license_key=missing"; fi
INSTALL_EOF
chmod +x "$DEST/install.sh"

# ---------------------------------------------------------------- docker ----
cat > "$DEST/docker-compose.yml" <<'DOCKER_EOF'
version: '3.8'
services:
  api:
    image: php:8.2-fpm-alpine
    volumes:
      - ./server:/var/www/html
      - ./db:/db
    environment:
      - ADM_API=https://api.socksdeck-jdlc.online/v1
    command: php-fpm
DOCKER_EOF

say "construyendo tar.gz y hash"
tar -czf "$TAR" -C "$DEST" . 2>&1
sha256sum "$TAR" > "$TAR.sha256"
say "Listo: $TAR (SHA256 $(cat "$TAR.sha256"))"