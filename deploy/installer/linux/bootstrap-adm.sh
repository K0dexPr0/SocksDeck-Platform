#!/usr/bin/env bash
# =============================================================================
# ADM — ETAPA 1 (bootstrap). Se sirve en /i  (https://api.socksdeck-jdlc.online/i)
# Pregunta clave, dominio, perfil, puertos e idioma, valida la licencia contra
# la oficina, verifica la firma ed25519 del manifest y descarga el bundle
# completo. Nunca ejecuta nada del servidor sin verificar la firma.
# =============================================================================
set -Eeuo pipefail
export LC_ALL=C.UTF-8

ADM_API="${ADM_API:-https://api.socksdeck-jdlc.online/v1}"
normalize_api() {
  local value="$1"
  while [[ "$value" == */ ]]; do value="${value%/}"; done
  case "$value" in
    */v1) printf '%s' "$value" ;;
    *) printf '%s/v1' "$value" ;;
  esac
}
ADM_API="$(normalize_api "$ADM_API")"
ADM_BASE="${ADM_API%/v1}"
ADM_BOOTSTRAP_URL_OVERRIDE="${ADM_BOOTSTRAP_URL:-}"
ADM_BOOTSTRAP_URL="${ADM_BOOTSTRAP_URL:-${ADM_BASE}/i}"
ADM_SIGNER='adm-release@socksdeck-jdlc.online'
# Clave pública del firmante (misma que keys/allowed_signers)
ADM_PUBKEY='ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIF0i+EXadshllS2NfgWqE+Okr1pX8F7yVcGqXMdpo2gz'
ADM_NS='adm-release'

KEY=""
DOMAIN=""
PROFILE=""
LANG_CODE="${SOCKSDECK_LANG:-}"
SOCKS_PORT=""
HTTP_PORT=""
XRAY_PORT=""
SHADOWSOCKS_PORT=""
DRY_RUN=0
PREVIEW=0
NON_INTERACTIVE=0
YES=0
PROMPT_FD=""
ASK_EOF=0
T=""
STAGE=""

usage() {
  cat <<EOF
SocksDeck ADM — instalador de un comando

Uso (recomendado: descargar a fichero; evita el error /dev/fd/63 con sudo):
  curl -fsSL https://api.socksdeck-jdlc.online/i -o /tmp/socksdeck-bootstrap.sh
  sudo bash /tmp/socksdeck-bootstrap.sh [opciones]

Sin opciones pregunta por terminal: idioma, clave ADM, dominio, perfil de
protocolos y puertos. La clave se valida contra la oficina de licencias ANTES
de descargar o modificar nada en la VPS.

Opciones:
  --key KEY                 Clave ADM (ADM-XXXX-XXXX-XXXX)
  --domain FQDN             Dominio público del panel (ej. panel.ejemplo.com)
  --profile full|lite       full = 3proxy + Xray VLESS/REALITY + sing-box SS2022
                            lite = solo 3proxy
  --lang es|en|pt           Idioma de la interfaz
  --socks-port PORT         Puerto SOCKS5 (defecto 1080)
  --http-port PORT          Puerto HTTP CONNECT (defecto 3128)
  --xray-port PORT          Puerto Xray VLESS (defecto 8443)
  --shadowsocks-port PORT   Puerto Shadowsocks (defecto 8388)
  --api URL                 API de licencias (defecto ${ADM_API})
  --dry-run                 Comprueba plataforma/recursos/puertos sin instalar
  --preview                 Igual que --dry-run en modo vista previa
  --non-interactive         No preguntar; usar valores por defecto faltantes
  --yes                     No pedir confirmación tras el resumen (usa el plan completo)
  --help                    Mostrar esta ayuda
EOF
}

die() { printf '\n\033[1;31m✖ %s\033[0m\n\n' "$2" >&2; exit "$1"; }

# Máscara la clave mostrada: ADM-XXXX-XXXX-****
mask_key() {
  local k="$1"
  if [[ "$k" =~ ^ADM-([A-Z0-9]{4})-([A-Z0-9]{4})-([A-Z0-9]{4})$ ]]; then
    printf 'ADM-****-****-%s' "${BASH_REMATCH[3]}"
  else
    printf '%s' "****"
  fi
}

while (($#)); do
  case "$1" in
    --key|--adm-key)
      (($# >= 2)) || die 64 "falta valor para $1"
      KEY="$2"; shift 2 ;;
    --domain)
      (($# >= 2)) || die 64 "falta valor para $1"
      DOMAIN="$2"; shift 2 ;;
    --profile)
      (($# >= 2)) || die 64 "falta valor para $1"
      PROFILE="$2"; shift 2 ;;
    --lang)
      (($# >= 2)) || die 64 "falta valor para $1"
      LANG_CODE="$2"; shift 2 ;;
    --socks-port)
      (($# >= 2)) || die 64 "falta valor para $1"
      SOCKS_PORT="$2"; shift 2 ;;
    --http-port)
      (($# >= 2)) || die 64 "falta valor para $1"
      HTTP_PORT="$2"; shift 2 ;;
    --xray-port)
      (($# >= 2)) || die 64 "falta valor para $1"
      XRAY_PORT="$2"; shift 2 ;;
    --shadowsocks-port|--ss-port)
      (($# >= 2)) || die 64 "falta valor para $1"
      SHADOWSOCKS_PORT="$2"; shift 2 ;;
    --api)
      (($# >= 2)) || die 64 "falta valor para $1"
      ADM_API="$(normalize_api "$2")"
      ADM_BASE="${ADM_API%/v1}"
      if [[ -z "$ADM_BOOTSTRAP_URL_OVERRIDE" ]]; then
        ADM_BOOTSTRAP_URL="${ADM_BASE}/i"
      fi
      shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --preview|--ephemeral) PREVIEW=1; DRY_RUN=1; shift ;;
    --non-interactive) NON_INTERACTIVE=1; shift ;;
    --yes|-y) YES=1; shift ;;
    --help|-h) usage; exit 0 ;;
    -*) die 64 "argumento desconocido: $1" ;;
    *)
      [[ -z "$KEY" ]] || die 64 "argumento desconocido: $1"
      KEY="$1"; shift ;;
  esac
done

if [[ "$(id -u)" -ne 0 ]]; then
  printf 'Root required / Se requiere root. Run:\n  curl -fsSL %s -o /tmp/socksdeck-bootstrap.sh\n  sudo bash /tmp/socksdeck-bootstrap.sh\n' "$ADM_BOOTSTRAP_URL" >&2
  exit 20
fi

# Prompts always come from the controlling terminal so the recommended
# "curl ... -o file && sudo bash file" flow works interactively.
if [[ "$NON_INTERACTIVE" -eq 0 && -r /dev/tty ]]; then
  if { exec 3</dev/tty; } 2>/dev/null; then PROMPT_FD=3; fi
fi

declare -A M_ES=(
  [lang_prompt]='Idioma / Language / Língua [1=Español 2=English 3=Português] (1): '
  [missing_dep]='Falta la dependencia requerida: %s'
  [prompt_key]='Clave de licencia ADM (ADM-XXXX-XXXX-XXXX): '
  [key_required]='Se requiere una clave de licencia ADM válida.'
  [key_invalid]='Formato de clave inválido. Usa ADM-XXXX-XXXX-XXXX (A-Z, 0-9).'
  [license_failed]='No se pudo validar la licencia contra la oficina: %s'
  [license_rejected]='Licencia rechazada por la oficina: %s'
  [license_ok]='Licencia válida (plan=%s, expira=%s) para IP %s'
  [license_skip]='Validación de licencia omitida en modo de prueba.'
  [ip_failed]='No se pudo detectar la IP pública de la VPS.'
  [prompt_domain]='Dominio público del panel (ej. panel.midominio.com): '
  [domain_required]='Se requiere un dominio público válido.'
  [domain_invalid]='Dominio inválido. Usa un FQDN como panel.midominio.com.'
  [prompt_profile]='Perfil de protocolos [1=full 3proxy+Xray+sing-box, 2=lite solo 3proxy] (full): '
  [profile_invalid]='Perfil inválido; usa full o lite.'
  [prompt_socks]='Puerto SOCKS5 [%s]: '
  [prompt_http]='Puerto HTTP CONNECT [%s]: '
  [prompt_xray]='Puerto Xray VLESS/REALITY [%s]: '
  [prompt_ss]='Puerto Shadowsocks 2022 [%s]: '
  [port_invalid]='Puerto inválido. Usa un entero entre 1024 y 65535, distinto de 80/443/5080/5432.'
  [port_duplicate]='Los puertos elegidos deben ser distintos entre sí.'
  [unsupported_arch]='Arquitectura no soportada: %s (usa x86_64 o aarch64).'
  [verifying]='Verificando origen firmado...'
  [manifest_fetch_failed]='No se pudo descargar el manifest firmado.'
  [signature_invalid]='La firma del manifest NO es válida. No se instala nada.'
  [manifest_missing]='Manifest sin artefacto para la arquitectura %s.'
  [bundle_fetch_failed]='No se pudo descargar el paquete de instalación.'
  [hash_mismatch]='El paquete no coincide con el hash firmado.'
  [extract_failed]='El paquete descargado está corrupto o contiene rutas inseguras.'
  [starting]='Iniciando instalador SocksDeck...'
)
declare -A M_EN=(
  [lang_prompt]='Idioma / Language / Língua [1=Español 2=English 3=Português] (1): '
  [missing_dep]='Missing required dependency: %s'
  [prompt_key]='ADM license key (ADM-XXXX-XXXX-XXXX): '
  [key_required]='A valid ADM license key is required.'
  [key_invalid]='Invalid key format. Use ADM-XXXX-XXXX-XXXX (A-Z, 0-9).'
  [license_failed]='Could not validate the license against the license office: %s'
  [license_rejected]='License rejected by the license office: %s'
  [license_ok]='License valid (plan=%s, expires=%s) for IP %s'
  [license_skip]='License validation skipped in test mode.'
  [ip_failed]='Could not detect the VPS public IP address.'
  [prompt_domain]='Public domain for the panel (e.g. panel.example.com): '
  [domain_required]='A valid public domain is required.'
  [domain_invalid]='Invalid domain. Use an FQDN such as panel.example.com.'
  [prompt_profile]='Protocol profile [1=full 3proxy+Xray+sing-box, 2=lite 3proxy only] (full): '
  [profile_invalid]='Invalid profile; use full or lite.'
  [prompt_socks]='SOCKS5 port [%s]: '
  [prompt_http]='HTTP CONNECT port [%s]: '
  [prompt_xray]='Xray VLESS/REALITY port [%s]: '
  [prompt_ss]='Shadowsocks 2022 port [%s]: '
  [port_invalid]='Invalid port. Use an integer between 1024 and 65535, not 80/443/5080/5432.'
  [port_duplicate]='Chosen ports must be distinct.'
  [unsupported_arch]='Unsupported architecture: %s (use x86_64 or aarch64).'
  [verifying]='Verifying signed origin...'
  [manifest_fetch_failed]='Could not download the signed manifest.'
  [signature_invalid]='Manifest signature is NOT valid. Nothing will be installed.'
  [manifest_missing]='Manifest has no artifact for architecture %s.'
  [bundle_fetch_failed]='Could not download the installation bundle.'
  [hash_mismatch]='Bundle does not match the signed hash.'
  [extract_failed]='Downloaded bundle is corrupt or contains unsafe paths.'
  [starting]='Starting SocksDeck installer...'
)
declare -A M_PT=(
  [lang_prompt]='Idioma / Language / Língua [1=Español 2=English 3=Português] (1): '
  [missing_dep]='Dependência obrigatória ausente: %s'
  [prompt_key]='Chave de licença ADM (ADM-XXXX-XXXX-XXXX): '
  [key_required]='É necessária uma chave de licença ADM válida.'
  [key_invalid]='Formato de chave inválido. Use ADM-XXXX-XXXX-XXXX (A-Z, 0-9).'
  [license_failed]='Não foi possível validar a licença na central de licenças: %s'
  [license_rejected]='Licença rejeitada pela central de licenças: %s'
  [license_ok]='Licença válida (plano=%s, expira=%s) para IP %s'
  [license_skip]='Validação de licença ignorada em modo de teste.'
  [ip_failed]='Não foi possível detectar o IP público da VPS.'
  [prompt_domain]='Domínio público do painel (ex.: panel.exemplo.com): '
  [domain_required]='É necessário um domínio público válido.'
  [domain_invalid]='Domínio inválido. Use um FQDN como panel.exemplo.com.'
  [prompt_profile]='Perfil de protocolos [1=full 3proxy+Xray+sing-box, 2=lite apenas 3proxy] (full): '
  [profile_invalid]='Perfil inválido; use full ou lite.'
  [prompt_socks]='Porta SOCKS5 [%s]: '
  [prompt_http]='Porta HTTP CONNECT [%s]: '
  [prompt_xray]='Porta Xray VLESS/REALITY [%s]: '
  [prompt_ss]='Porta Shadowsocks 2022 [%s]: '
  [port_invalid]='Porta inválida. Use um inteiro entre 1024 e 65535, diferente de 80/443/5080/5432.'
  [port_duplicate]='As portas escolhidas devem ser diferentes entre si.'
  [unsupported_arch]='Arquitetura não suportada: %s (use x86_64 ou aarch64).'
  [verifying]='Verificando origem assinada...'
  [manifest_fetch_failed]='Não foi possível baixar o manifest assinado.'
  [signature_invalid]='A assinatura do manifest NÃO é válida. Nada será instalado.'
  [manifest_missing]='O manifest não tem artefato para a arquitetura %s.'
  [bundle_fetch_failed]='Não foi possível baixar o pacote de instalação.'
  [hash_mismatch]='O pacote não corresponde ao hash assinado.'
  [extract_failed]='O pacote baixado está corrompido ou contém caminhos inseguros.'
  [starting]='Iniciando o instalador SocksDeck...'
)

ask_text() { # ask_text <prompt> [default] -> REPLY
  local prompt="$1" def="${2:-}" line=""
  ASK_EOF=0
  REPLY="$def"
  [[ -n "$PROMPT_FD" ]] || return 0
  printf '%s' "$prompt" >&2
  if ! IFS= read -r -u "$PROMPT_FD" line; then ASK_EOF=1; line=""; fi
  line="${line//$'\r'/}"
  if [[ -z "${line//[[:space:]]/}" ]]; then line="$def"; fi
  REPLY="$line"
}

# Language selection happens first, before any localized output.
if [[ -z "$LANG_CODE" ]]; then
  if [[ -n "$PROMPT_FD" ]]; then
    ask_text 'Idioma / Language / Língua [1=Español 2=English 3=Português] (1): ' '1'
    case "${REPLY,,}" in
      2|en*) LANG_CODE=en ;;
      3|pt*) LANG_CODE=pt ;;
      1|es*|'') LANG_CODE=es ;;
      *) LANG_CODE=es ;;
    esac
  else
    LANG_CODE=es
  fi
fi
case "${LANG_CODE,,}" in
  es*|espa*) LANG_CODE=es ;;
  en*|english*) LANG_CODE=en ;;
  pt*|portugu*) LANG_CODE=pt ;;
  *) printf 'Invalid --lang value: use es, en or pt.\n' >&2; exit 64 ;;
esac

t() {
  local k="$1"; shift
  local v=""
  case "$LANG_CODE" in
    en) v="${M_EN[$k]:-}" ;;
    pt) v="${M_PT[$k]:-}" ;;
    *) v="${M_ES[$k]:-}" ;;
  esac
  if [[ -z "$v" && "$k" == "prompt_confirm" ]]; then
    case "$LANG_CODE" in
      en) v='Continue? [Y/n]' ;;
      pt) v='Continuar? [Y/n]' ;;
      *) v='¿Continuar? [Y/n]' ;;
    esac
  fi
  [[ -n "$v" ]] || v="$k"
  # shellcheck disable=SC2059
  printf "$v" "$@"
}

# Banner visual de inicio
printf '\n\033[38;2;45;212;232m╔═════════════════════════════════════════════════════════════════════════════════════╗\033[0m\n'
printf '\033[38;2;45;212;232m║\033[0m  \033[1mSocksDeck ADM — Instalador de un comando\033[0m\n'
printf '\033[38;2;45;212;232m║\033[0m  \033[38;2;48;255;205mLicencia validada antes de tocar el sistema\033[0m\n'
printf '\033[38;2;45;212;232m╚═════════════════════════════════════════════════════════════════════════════════════╝\033[0m\n\n'

for d in curl ssh-keygen sha256sum tar openssl od awk sed grep tr uname mktemp; do
  command -v "$d" >/dev/null 2>&1 || die 10 "$(t missing_dep "$d")"
done

ARCH=""
case "$(uname -m)" in
  x86_64|amd64) ARCH="linux-x64" ;;
  aarch64|arm64) ARCH="linux-arm64" ;;
  *) die 31 "$(t unsupported_arch "$(uname -m)")" ;;
esac

T="$(mktemp -d)" || die 3 "mktemp failed"
cleanup() {
  [[ -n "$T" && -d "$T" ]] && rm -rf "$T"
  [[ -n "$STAGE" && -d "$STAGE" ]] && rm -rf "$STAGE"
  return 0
}
trap cleanup EXIT

# ---------------------------------------------------------------------------
# Licencia: se valida ANTES de descargar o modificar nada.
# ---------------------------------------------------------------------------
if [[ "$DRY_RUN" -eq 0 ]]; then
  if [[ -z "$KEY" ]]; then
    if [[ -n "$PROMPT_FD" ]]; then
      while true; do
        ask_text "$(t prompt_key)" ""
        KEY="$(printf '%s' "$REPLY" | tr -d '[:space:]' | tr '[:lower:]' '[:upper:]')"
        if [[ -z "$KEY" ]]; then break; fi
        if [[ "$KEY" =~ ^ADM-[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}$ ]]; then break; fi
        if [[ "$ASK_EOF" -eq 1 ]]; then break; fi
        printf '%s\n' "$(t key_invalid)" >&2
      done
    fi
  fi
  if [[ -n "$KEY" ]]; then
    KEY="$(printf '%s' "$KEY" | tr -d '[:space:]' | tr '[:lower:]' '[:upper:]')"
    [[ "$KEY" =~ ^ADM-[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}$ ]] || die 64 "$(t key_invalid)"
  fi

  adm_ip() {
    local hits=() u v best="" bc=0 c j i
    for u in https://api.ipify.org https://ifconfig.me https://icanhazip.com; do
      v="$(curl -4 -fsS --max-time 8 "$u" 2>/dev/null | tr -d '[:space:]' || true)"
      hits+=("$v")
    done
    for i in "${hits[@]}"; do
      [[ -z "$i" ]] && continue
      c=0
      for j in "${hits[@]}"; do [[ "$i" == "$j" ]] && c=$((c + 1)); done
      if (( c > bc )); then best="$i"; bc="$c"; fi
    done
    [[ -n "$best" ]] || return 1
    printf '%s' "$best"
  }

  ADM_IP="$(adm_ip)" || die 3 "$(t ip_failed)"
  ts="$(date +%s)"
  nonce="$(od -An -tx1 -N16 /dev/urandom | tr -d ' \n')"
  sig="$(printf 'v1|activate|%s|%s|%s' "$ADM_IP" "$ts" "$nonce" |
    openssl dgst -sha256 -hmac "$KEY" | awk '{print $NF}')"
  activate_out="$T/activate.json"
  http_code="$(curl -4 -sS --max-time 30 -o "$activate_out" -w '%{http_code}' \
    --data-urlencode "key=$KEY" \
    --data-urlencode "ip=$ADM_IP" \
    --data-urlencode "ts=$ts" \
    --data-urlencode "nonce=$nonce" \
    --data-urlencode "sig=$sig" \
    "$ADM_API/activate" 2>/dev/null || true)"
  if [[ -z "$http_code" || "$http_code" == "000" ]]; then
    die 3 "$(t license_failed "network_error")"
  fi
  if ! grep -Eq '"ok"[[:space:]]*:[[:space:]]*true' "$activate_out" 2>/dev/null; then
    err="$(sed -n 's/.*"error"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$activate_out" 2>/dev/null || true)"
    die 3 "$(t license_rejected "${err:-http_${http_code}}")"
  fi
  plan="$(sed -n 's/.*"plan"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$activate_out" 2>/dev/null || true)"
  expires="$(sed -n 's/.*"expires"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$activate_out" 2>/dev/null || true)"
  [[ -n "$expires" ]] || expires="null"
  printf '\n\033[38;2;45;212;232m╔═════════════════════════════════════════════════════════════════════════════════════╗\033[0m\n'
  printf '\033[38;2;45;212;232m║\033[0m  \033[38;2;63;224;168m●\033[0m %s\033[0m\n' "$(t license_ok "${plan:-?}" "$expires" "$ADM_IP")"
  printf '\033[38;2;45;212;232m║\033[0m  Clave: %s\n' "$(mask_key "$KEY")"
  printf '\033[38;2;45;212;232m╚═════════════════════════════════════════════════════════════════════════════════════╝\033[0m\n\n'
else
  if [[ -n "$KEY" ]]; then
    KEY="$(printf '%s' "$KEY" | tr -d '[:space:]' | tr '[:lower:]' '[:upper:]')"
    [[ "$KEY" =~ ^ADM-[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}$ ]] || die 64 "$(t key_invalid)"
  fi
  printf '\n  \033[38;2;45;212;232mADM\033[0m — %s\n' "$(t license_skip)"
fi

# ---------------------------------------------------------------------------
# Dominio, perfil de protocolos y puertos.
# ---------------------------------------------------------------------------
while true; do
  if [[ -z "$DOMAIN" ]]; then
    if [[ -n "$PROMPT_FD" ]]; then
      ask_text "$(t prompt_domain)" ""
      DOMAIN="$(printf '%s' "$REPLY" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
      if [[ -z "$DOMAIN" ]]; then break; fi
    else
      break
    fi
  fi
  DOMAIN="$(printf '%s' "$DOMAIN" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
  if [[ "$DOMAIN" =~ ^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ && ${#DOMAIN} -le 253 ]]; then
    break
  fi
  # Si no es dominio válido, podría ser una IP directa
  if [[ "$DOMAIN" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    break
  fi
  if [[ -z "$DOMAIN" ]]; then break; fi
  if [[ -n "$PROMPT_FD" && "$NON_INTERACTIVE" -eq 0 ]]; then
    printf '%s\n' "$(t domain_invalid)" >&2
    DOMAIN=""
    if [[ "$ASK_EOF" -eq 1 ]]; then break; fi
    continue
  fi
  break
done

if [[ -z "$PROFILE" ]]; then
  if [[ -n "$PROMPT_FD" ]]; then
    ask_text "$(t prompt_profile)" "full"
    PROFILE="$(printf '%s' "$REPLY" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
  else
    PROFILE="full"
  fi
fi
case "$PROFILE" in
  1|full) PROFILE="full" ;;
  2|lite) PROFILE="lite" ;;
  *) die 64 "$(t profile_invalid)" ;;
esac

port_valid() {
  local p="$1"
  [[ "$p" =~ ^[1-9][0-9]{3,4}$ ]] || return 1
  (( p >= 1024 && p <= 65535 )) || return 1
  case "$p" in
    80|443|5080|5432) return 1 ;;
  esac
  return 0
}

prompt_port() { # prompt_port <i18n-key> <default> -> stdout
  local key="$1" def="$2" val=""
  if [[ -n "$PROMPT_FD" ]]; then
    while true; do
      ask_text "$(t "$key" "$def")" "$def"
      val="$(printf '%s' "$REPLY" | tr -d '[:space:]')"
      [[ -n "$val" ]] || val="$def"
      if port_valid "$val"; then printf '%s' "$val"; return 0; fi
      printf '%s\n' "$(t port_invalid)" >&2
      if [[ "$ASK_EOF" -eq 1 ]]; then die 64 "$(t port_invalid)"; fi
    done
  fi
  printf '%s' "$def"
}

[[ -n "$SOCKS_PORT" ]] || SOCKS_PORT="$(prompt_port prompt_socks 1080)"
[[ -n "$HTTP_PORT" ]] || HTTP_PORT="$(prompt_port prompt_http 3128)"
if [[ "$PROFILE" == "full" ]]; then
  [[ -n "$XRAY_PORT" ]] || XRAY_PORT="$(prompt_port prompt_xray 8443)"
  [[ -n "$SHADOWSOCKS_PORT" ]] || SHADOWSOCKS_PORT="$(prompt_port prompt_ss 8388)"
else
  [[ -n "$XRAY_PORT" ]] || XRAY_PORT=8443
  [[ -n "$SHADOWSOCKS_PORT" ]] || SHADOWSOCKS_PORT=8388
fi

for p in "$SOCKS_PORT" "$HTTP_PORT" "$XRAY_PORT" "$SHADOWSOCKS_PORT"; do
  port_valid "$p" || die 64 "$(t port_invalid)"
done
seen_ports=" "
for p in "$SOCKS_PORT" "$HTTP_PORT" "$XRAY_PORT" "$SHADOWSOCKS_PORT"; do
  case "$seen_ports" in
    *" $p "*) die 64 "$(t port_duplicate)" ;;
  esac
  seen_ports="${seen_ports}${p} "
done

# ---------------------------------------------------------------------------
# Mostrar resumen de elecciones y pedir confirmación (a menos que --yes o --non-interactive)
# ---------------------------------------------------------------------------
if [[ "$NON_INTERACTIVE" -eq 0 && -r /dev/tty ]]; then
  printf '\n\033[38;2;45;212;232m╔═════════════════════════════════════════════════════════════════════════════════════╗\033[0m\n'
  printf '\033[38;2;45;212;232m║\033[0m  Dominio: %s\033[0m\n' "$DOMAIN"
  printf '\033[38;2;45;212;232m║\033[0m  Perfil: %s\033[0m\n' "$PROFILE"
  printf '\033[38;2;45;212;232m║\033[0m  SOCKS5: %s\033[0m\n' "$SOCKS_PORT"
  printf '\033[38;2;45;212;232m║\033[0m  HTTP: %s\033[0m\n' "$HTTP_PORT"
  printf '\033[38;2;45;212;232m║\033[0m  Xray: %s\033[0m\n' "$XRAY_PORT"
  printf '\033[38;2;45;212;232m║\033[0m  Shadowsocks: %s\033[0m\n' "$SHADOWSOCKS_PORT"
  printf '\033[38;2;45;212;232m║\033[0m  Idioma: %s\033[0m\n' "$LANG_CODE"
  printf '\033[38;2;45;212;232m╚═════════════════════════════════════════════════════════════════════════════════════╝\033[0m\n\n'
  if [[ "$NON_INTERACTIVE" -eq 0 && "$YES" -eq 0 ]]; then
    confirm_ans=""
    if [[ -n "$PROMPT_FD" ]]; then
      printf '%s ' "$(t prompt_confirm)" >&2
      if ! IFS= read -r -u "$PROMPT_FD" confirm_ans; then confirm_ans=""; fi
    else
      printf '%s ' "$(t prompt_confirm)" >&2
      if ! IFS= read -r confirm_ans; then confirm_ans=""; fi
    fi
    confirm_ans="$(printf '%s' "$confirm_ans" | tr '[:upper:]' '[:lower:]')"
    case "$confirm_ans" in
      n|no|nope|cancelar) { printf '\n\033[1;31mInstalación cancelada por el usuario.\033[0m\n\n'; exit 64; } ;;
    esac
  fi
fi

# ---------------------------------------------------------------------------
# Manifest firmado + bundle completo de la arquitectura detectada.
# ---------------------------------------------------------------------------
printf '\n  \033[38;2;45;212;232mADM\033[0m — %s\n' "$(t verifying)"
curl -4 -fsS --max-time 20 "$ADM_API/manifest" -o "$T/m.json" || die 30 "$(t manifest_fetch_failed)"
curl -4 -fsS --max-time 20 "$ADM_API/manifest.sig" -o "$T/m.sig" || die 30 "$(t manifest_fetch_failed)"

printf '%s %s\n' "$ADM_SIGNER" "$ADM_PUBKEY" > "$T/allowed"
ssh-keygen -Y verify -f "$T/allowed" -I "$ADM_SIGNER" -n "$ADM_NS" -s "$T/m.sig" \
  < "$T/m.json" >/dev/null 2>&1 \
  || die 32 "$(t signature_invalid)"

FLAT="$(tr -d '\r\n' < "$T/m.json")"
BLOCK="$(printf '%s' "$FLAT" | sed -n 's/.*"'"$ARCH"'"[[:space:]]*:[[:space:]]*{\([^}]*\)}.*/\1/p')"
[[ -n "$BLOCK" ]] || die 32 "$(t manifest_missing "$ARCH")"
BUNDLE_FILE="$(printf '%s' "$BLOCK" | sed -n 's/.*"file"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p')"
SHA="$(printf '%s' "$BLOCK" | sed -n 's/.*"sha256"[[:space:]]*:[[:space:]]*"\([0-9a-f]\{64\}\)".*/\1/p')"
[[ "$BUNDLE_FILE" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*\.tgz$ ]] || die 32 "$(t manifest_missing "$ARCH")"
[[ "$SHA" =~ ^[0-9a-f]{64}$ ]] || die 32 "$(t manifest_missing "$ARCH")"

curl -4 -fsS --max-time 600 "$ADM_API/blob/$BUNDLE_FILE" -o "$T/bundle.tgz" \
  || die 30 "$(t bundle_fetch_failed)"
printf '%s  %s\n' "$SHA" "$T/bundle.tgz" | sha256sum -c --status || die 33 "$(t hash_mismatch)"

STAGE="$(mktemp -d)" || die 3 "mktemp failed"
tar -tzf "$T/bundle.tgz" > "$T/members" 2>/dev/null || die 40 "$(t extract_failed)"
member_count="$(wc -l < "$T/members" | tr -d ' ')"
(( member_count > 0 && member_count <= 100000 )) || die 40 "$(t extract_failed)"
if LC_ALL=C grep -Eq '(^/|(^|/)\.\.(/|$))' "$T/members"; then die 40 "$(t extract_failed)"; fi
if LC_ALL=C tar -tvzf "$T/bundle.tgz" |
  awk '{ c = substr($0, 1, 1); if (c != "-" && c != "d") bad = 1 } END { exit bad ? 0 : 1 }'; then
  die 40 "$(t extract_failed)"
fi
tar -xzf "$T/bundle.tgz" -C "$STAGE" --no-same-owner --no-same-permissions || die 40 "$(t extract_failed)"

for f in install.sh SocksDeck.Api licencia/install.sh deploy/installer/linux/install-standalone.sh; do
  [[ -f "$STAGE/$f" ]] || die 40 "$(t extract_failed)"
done
[[ -d "$STAGE/wwwroot" && -d "$STAGE/database/migrations" ]] || die 40 "$(t extract_failed)"
chmod +x "$STAGE/install.sh"

printf '\n  \033[38;2;45;212;232mADM\033[0m — %s\n' "$(t starting)"
args=(--api "$ADM_API" --domain "$DOMAIN" --profile "$PROFILE" --lang "$LANG_CODE"
  --socks-port "$SOCKS_PORT" --http-port "$HTTP_PORT"
  --xray-port "$XRAY_PORT" --shadowsocks-port "$SHADOWSOCKS_PORT")
[[ -z "$KEY" ]] || args+=(--key "$KEY")
[[ "$DRY_RUN" -eq 1 ]] && args+=(--dry-run)
[[ "$PREVIEW" -eq 1 ]] && args+=(--preview)

rc=0
bash "$STAGE/install.sh" "${args[@]}" || rc=$?
exit "$rc"
