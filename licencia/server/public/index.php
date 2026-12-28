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