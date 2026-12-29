#!/usr/bin/env bash
# Panel ADM VPS de SocksDeck — menú interactivo con submenús seguros.
set -Eeuo pipefail
if [[ "$EUID" -ne 0 ]]; then echo "Ejecuta: sudo socksdeck-adm" >&2; exit 77; fi

adm_wait_enter() { read -r -p 'Pulsa Intro para continuar...' _ || true; }

# ── Apariencia del menú principal: cajas, colores y datos reales ──
# Tema persistente en /etc/socksdeck/menu-theme: neon|azul|verde|ambar|rojo|mono
# (Tema del menú). Sin NO_COLOR, sin TERM=dumb y solo en terminal real; si no, vacío.
ADM_C_RESET="" ADM_C_BORDER="" ADM_C_LABEL="" ADM_C_VALUE="" ADM_C_MENU=""
ADM_C_NUM="" ADM_C_ON="" ADM_C_OFF="" ADM_C_UNK="" ADM_C_UNDER="" ADM_C_PROMPT=""
ADM_THEME="neon"
adm_init_colors() {
  local theme="neon" depth="16"
  if [[ "${COLORTERM:-}" == *truecolor* || "${COLORTERM:-}" == *24bit* || "${TERM:-}" == *256color* ]]; then depth="256"; fi
  if [[ -n "${SOCKSDECK_MENU_THEME:-}" ]]; then
    theme="$SOCKSDECK_MENU_THEME"
  elif [[ -r /etc/socksdeck/menu-theme ]]; then
    theme="$(head -n 1 /etc/socksdeck/menu-theme 2>/dev/null)" || true
  fi
  if [[ -z "$theme" ]]; then theme="neon"; fi
  ADM_THEME="$theme"
  ADM_C_RESET=$'\e[0m'
  ADM_C_BORDER=$'\e[1;34m'
  ADM_C_LABEL=$'\e[1;94m'
  ADM_C_VALUE=$'\e[38;5;215m'
  ADM_C_MENU=$'\e[94m'
  ADM_C_NUM=$'\e[38;5;215m'
  ADM_C_ON=$'\e[1;32m'
  ADM_C_OFF=$'\e[1;31m'
  ADM_C_UNK=$'\e[33m'
  ADM_C_UNDER=$'\e[4m'
  ADM_C_PROMPT=$'\e[1;32m'
  case "$theme" in
    neon|neon-green|verde-neón)
      if [[ "$depth" == "256" ]]; then
        ADM_C_BORDER=$'\e[38;5;48m'; ADM_C_LABEL=$'\e[38;5;82m'; ADM_C_VALUE=$'\e[38;5;157m'
        ADM_C_MENU=$'\e[38;5;82m'; ADM_C_NUM=$'\e[38;5;48m'; ADM_C_PROMPT=$'\e[38;5;82m'
      else
        ADM_C_BORDER=$'\e[1;32m'; ADM_C_LABEL=$'\e[1;92m'; ADM_C_VALUE=$'\e[1;97m'
        ADM_C_MENU=$'\e[92m'; ADM_C_NUM=$'\e[1;92m'; ADM_C_PROMPT=$'\e[1;92m'
      fi
      ;;
    verde)
      ADM_C_BORDER=$'\e[1;32m'; ADM_C_LABEL=$'\e[1;92m'; ADM_C_VALUE=$'\e[33m'
      ADM_C_MENU=$'\e[92m'; ADM_C_NUM=$'\e[33m'; ADM_C_PROMPT=$'\e[1;36m'
      ;;
    ambar|ámbar)
      ADM_C_BORDER=$'\e[1;33m'; ADM_C_LABEL=$'\e[1;93m'; ADM_C_VALUE=$'\e[96m'
      ADM_C_MENU=$'\e[93m'; ADM_C_NUM=$'\e[96m'; ADM_C_PROMPT=$'\e[1;93m'
      ;;
    rojo)
      ADM_C_BORDER=$'\e[1;31m'; ADM_C_LABEL=$'\e[1;91m'; ADM_C_VALUE=$'\e[33m'
      ADM_C_MENU=$'\e[91m'; ADM_C_NUM=$'\e[33m'; ADM_C_PROMPT=$'\e[1;91m'
      ;;
    mono|sin-color)
      ADM_C_RESET=""; ADM_C_BORDER=""; ADM_C_LABEL=""; ADM_C_VALUE=""; ADM_C_MENU=""
      ADM_C_NUM=""; ADM_C_ON=""; ADM_C_OFF=""; ADM_C_UNK=""; ADM_C_UNDER=""; ADM_C_PROMPT=""
      ;;
  esac
  if [[ ! -t 1 || -n "${NO_COLOR:-}" || "${TERM:-dumb}" == "dumb" ]]; then
    ADM_C_RESET=""; ADM_C_BORDER=""; ADM_C_LABEL=""; ADM_C_VALUE=""; ADM_C_MENU=""
    ADM_C_NUM=""; ADM_C_ON=""; ADM_C_OFF=""; ADM_C_UNK=""; ADM_C_UNDER=""; ADM_C_PROMPT=""
  fi
}
adm_init_colors

# ── i18n: librería compartida (instalada o del repo) con respaldo ──
SD_I18N_LOADED=0
for _sd_candidate in "${SOCKSDECK_I18N_LIB:-}" "/usr/local/share/socksdeck-menu/socksdeck-i18n.sh" "$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/lib/socksdeck-i18n.sh"; do
  if [[ -n "$_sd_candidate" && -r "$_sd_candidate" ]]; then
    source "$_sd_candidate"
    SD_I18N_LOADED=1
    break
  fi
done
unset _sd_candidate
if ! declare -F sd_t >/dev/null 2>&1; then
  declare -A SD_I18N_ES=(
    [access_terminal]="TERMINAL DE ACCESO" [system_word]="SISTEMA"
    [preview_word]="vista previa" [preview_note]="solo exploración: las acciones que modifican el sistema están bloqueadas"
    [no_available]="no disponible" [query_failed]="Fallo al consultar"
    [os_label]="Sistema operativo" [domain_label]="Dominio"
    [disk_label]="Disco" [reboot_label]="Reinicio"
    [uptime_label]="Tiempo activo" [load_label]="Carga promedio"
    [developer_label]="Desarrollador" [main_menu_title]="MENÚ PRINCIPAL (01-14, con cero inicial)"
    [direct_title]="ACCESOS DIRECTOS (1-9, sin cero inicial)" [help_line]="01-14 menú · 1-9 directos · 05=Configuración · 5=Métodos · 0 Salir"
    [menu_word]="Menú" [exit_label]="Salir"
    [version_label]="Versión" [user_label]="Usuario"
    [expires_label]="Expira en" [last_update]="última actualización"
    [not_registered]="Sin registrar" [no_expiry]="Sin caducidad"
    [expires_days]="%s días" [expired_days]="Venció hace %s días"
    [active]="Activo" [inactive]="Inactivo"
    [settings_label]="Configuración" [test_label]="Prueba"
    [backup_label]="Respaldo" [add_domain_label]="Agregar dominio"
    [domain_agents_label]="Dominio / CLOUDFLARE / NS" [running_label]="En ejecución"
    [ws_port_label]="Puerto WS (OVPN)" [install_bot_label]="Instalar bot"
    [bandwidth_label]="Ancho de banda" [theme_label]="Tema del menú"
    [update_script_label]="Actualizar script" [language_label]="Idioma"
    [theme_neon]="verde neón" [theme_blue]="azul"
    [theme_green]="verde" [theme_amber]="ámbar"
    [theme_red]="rojo" [theme_mono]="monocromo"
    [back_label]="Volver"
    [ssh_auto_menu]="Menú automático SSH" [ssh_auto_enabled]="Activado" [ssh_auto_disabled]="Desactivado"
    [ssh_auto_enable]="Activar menú automático" [ssh_auto_disable]="Desactivar menú automático"
  )
  declare -A SD_I18N_EN=(
    [access_terminal]="ACCESS TERMINAL" [system_word]="SYSTEM"
    [preview_word]="preview" [preview_note]="exploration only: system-changing actions are blocked"
    [no_available]="not available" [query_failed]="Query failed"
    [os_label]="Operating system" [domain_label]="Domain"
    [disk_label]="Disk" [reboot_label]="Reboot"
    [uptime_label]="Uptime" [load_label]="Average load"
    [developer_label]="Developer" [main_menu_title]="MAIN MENU (01-14, with leading zero)"
    [direct_title]="DIRECT SHORTCUTS (1-9, no leading zero)" [help_line]="01-14 menu · 1-9 shortcuts · 05=Settings · 5=Métodos · 0 Exit"
    [menu_word]="Menu" [exit_label]="Exit"
    [version_label]="Version" [user_label]="User"
    [expires_label]="Expires in" [last_update]="last update"
    [not_registered]="Not registered" [no_expiry]="No expiry"
    [expires_days]="%s days" [expired_days]="Expired %s days ago"
    [active]="Active" [inactive]="Inactive"
    [settings_label]="Settings" [test_label]="Test"
    [backup_label]="Backup" [add_domain_label]="Add domain"
    [domain_agents_label]="Domain / CLOUDFLARE / NS" [running_label]="Running"
    [ws_port_label]="WS Port (OVPN)" [install_bot_label]="Install bot"
    [bandwidth_label]="Bandwidth" [theme_label]="Menu theme"
    [update_script_label]="Update script" [language_label]="Language"
    [theme_neon]="neon green" [theme_blue]="blue"
    [theme_green]="green" [theme_amber]="amber"
    [theme_red]="red" [theme_mono]="monochrome"
    [back_label]="Back"
    [ssh_auto_menu]="Automatic SSH menu" [ssh_auto_enabled]="Enabled" [ssh_auto_disabled]="Disabled"
    [ssh_auto_enable]="Enable automatic menu" [ssh_auto_disable]="Disable automatic menu"
  )
  declare -A SD_I18N_PT=(
    [access_terminal]="TERMINAL DE ACESSO" [system_word]="SISTEMA"
    [preview_word]="pré-visualização" [preview_note]="apenas exploração: ações que alteram o sistema estão bloqueadas"
    [no_available]="não disponível" [query_failed]="Falha na consulta"
    [os_label]="Sistema operacional" [domain_label]="Domínio"
    [disk_label]="Disco" [reboot_label]="Reinicialização"
    [uptime_label]="Tempo ativo" [load_label]="Carga média"
    [developer_label]="Desenvolvedor" [main_menu_title]="MENU PRINCIPAL (01-14, com zero inicial)"
    [direct_title]="ACESSOS DIRETOS (1-9, sem zero inicial)" [help_line]="01-14 menu · 1-9 diretos · 05=Configuração · 5=Métodos · 0 Sair"
    [menu_word]="Menu" [exit_label]="Sair"
    [version_label]="Versão" [user_label]="Usuário"
    [expires_label]="Expira em" [last_update]="última atualização"
    [not_registered]="Não registrado" [no_expiry]="Sem validade"
    [expires_days]="%s dias" [expired_days]="Expirou há %s dias"
    [active]="Ativo" [inactive]="Inativo"
    [settings_label]="Configuração" [test_label]="Teste"
    [backup_label]="Cópia de segurança" [add_domain_label]="Adicionar domínio"
    [domain_agents_label]="Domínio / CLOUDFLARE / NS" [running_label]="Em execução"
    [ws_port_label]="Porta WS (OVPN)" [install_bot_label]="Instalar bot"
    [bandwidth_label]="Largura de banda" [theme_label]="Tema do menu"
    [update_script_label]="Atualizar script" [language_label]="Idioma"
    [theme_neon]="verde néon" [theme_blue]="azul"
    [theme_green]="verde" [theme_amber]="âmbar"
    [theme_red]="vermelho" [theme_mono]="monocromático"
    [back_label]="Voltar"
    [ssh_auto_menu]="Menu SSH automático" [ssh_auto_enabled]="Ativado" [ssh_auto_disabled]="Desativado"
    [ssh_auto_enable]="Ativar menu automático" [ssh_auto_disable]="Desativar menu automático"
  )
  SD_LANG="es"
  sd_t() {
    local k="${1:-}" v=""
    case "${SD_LANG:-es}" in
      en) v="${SD_I18N_EN[$k]:-}" ;;
      pt) v="${SD_I18N_PT[$k]:-}" ;;
      *) v="${SD_I18N_ES[$k]:-}" ;;
    esac
    if [[ -z "$v" ]]; then v="${SD_I18N_ES[$k]:-$k}"; fi
    printf '%s' "$v"
  }
fi
SD_CLI_LANG=""
while (($#)); do
  case "$1" in
    --lang) if [[ $# -ge 2 ]]; then SD_CLI_LANG="$2"; shift 2; else shift; fi ;;
    --preview|--ephemeral) SOCKSDECK_PREVIEW=1; export SOCKSDECK_PREVIEW; shift ;;
    *) shift ;;
  esac
done
adm_pick_lang() {
  case "$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')" in
    es*|español*|espanhol*) SD_LANG="es" ;;
    en*|english*) SD_LANG="en" ;;
    pt*|po*|português*|portugues*) SD_LANG="pt" ;;
    *) return 1 ;;
  esac
}
if ! adm_pick_lang "$SD_CLI_LANG"; then
  if ! adm_pick_lang "${SOCKSDECK_LANG:-}"; then
    adm_pick_lang "$(head -n 1 /etc/socksdeck/lang 2>/dev/null | tr -d '\r')" || SD_LANG="es"
  fi
fi
export SOCKSDECK_LANG="$SD_LANG"
unset -f adm_pick_lang

ADM_BOX_W=80
ADM_BOX_INNER=78
ADM_SVC_PLAIN=""
ADM_SVC_COLORED=""

# Ancho visible real: descuenta secuencias ANSI y cuenta 2 las columnas
# de caracteres anchos (CJK/emoji), 0 las marcas combinantes. Funciona
# igual con bash en modo bytes (C) o multibyte (UTF-8).
adm_visible_width() {
  local s="${1:-}" mode="byte" sample="─" len=0 i=0 j=0 b=0 b2=0 cp=0 adv=1 w=0 state=0
  if (( ${#sample} == 1 )); then mode="char"; fi
  len=${#s}
  while (( i < len )); do
    printf -v b '%d' "'${s:i:1}" 2>/dev/null || b=0
    if (( state == 1 )); then
      if (( b == 91 )); then state=2; else state=0; fi
      i=$((i + 1))
      continue
    fi
    if (( state == 2 )); then
      i=$((i + 1))
      if (( b >= 64 && b <= 126 )); then state=0; fi
      continue
    fi
    if (( b == 27 )); then state=1; i=$((i + 1)); continue; fi
    if [[ "$mode" == "char" ]]; then
      cp=$b; adv=1
    elif (( b < 128 )); then
      cp=$b; adv=1
    elif (( b >= 240 )); then
      cp=$((b & 7)); adv=4
    elif (( b >= 224 )); then
      cp=$((b & 15)); adv=3
    elif (( b >= 192 )); then
      cp=$((b & 31)); adv=2
    else
      cp=$b; adv=1
    fi
    if [[ "$mode" == "byte" && $adv -gt 1 ]]; then
      for ((j = 1; j < adv && i + j < len; j++)); do
        printf -v b2 '%d' "'${s:i+j:1}" 2>/dev/null || b2=0
        cp=$(((cp << 6) | (b2 & 63)))
      done
    fi
    if (( cp >= 0x300 && cp <= 0x36f || cp == 0x200b || cp == 0xfe0f )); then
      :
    elif (( cp >= 0x1100 && cp <= 0x115f || cp >= 0x2e80 && cp <= 0xa4cf || cp >= 0xac00 && cp <= 0xd7a3 || cp >= 0xf900 && cp <= 0xfaff || cp >= 0xfe30 && cp <= 0xfe6f || cp >= 0xff00 && cp <= 0xff60 || cp >= 0x1f300 && cp <= 0x1faff || cp >= 0x20000 && cp <= 0x2fffd )); then
      w=$((w + 2))
    else
      w=$((w + 1))
    fi
    i=$((i + adv))
  done
  printf '%s' "$w"
}

ADM_SPACES=""
adm_spaces() { # $1=cantidad -> ADM_SPACES
  ADM_SPACES=""
  if (( ${1:-0} > 0 )); then printf -v ADM_SPACES '%*s' "$1" ''; fi
}

# Vista previa: --preview/SOCKSDECK_PREVIEW=1, falta /proc o systemctl, o WSL/Windows.
# En ese entorno los datos "reales" serían engañosos (loadavg sintético...).
adm_is_preview() {
  if [[ "${SOCKSDECK_PREVIEW:-}" == "1" ]]; then return 0; fi
  if [[ ! -d /proc ]]; then return 0; fi
  if [[ ! -r /proc/uptime && ! -r /proc/stat && ! -r /proc/meminfo ]]; then return 0; fi
  if ! command -v systemctl >/dev/null 2>&1; then return 0; fi
  if [[ -n "${WSL_DISTRO_NAME:-}" ]]; then return 0; fi
  if grep -qiE 'microsoft|wsl' /proc/version 2>/dev/null; then return 0; fi
  return 1
}

# Guardián de vista previa: devuelve 0 (y avisa) si la acción debe bloquearse.
adm_preview_guard() {
  if adm_is_preview; then
    printf '\n  %s: %s\n' "$(sd_t preview_word)" "$(sd_t preview_note)"
    return 0
  fi
  return 1
}

adm_estado_es() { # ON|OFF|— -> Activo|Inactivo|— (localizado vía sd_t)
  case "${1:-}" in
    ON) printf '%s' "$(sd_t active)" ;;
    OFF) printf '%s' "$(sd_t inactive)" ;;
    *) printf '—' ;;
  esac
}

adm_box_width() {
  local cols=80
  if [[ "${COLUMNS:-}" =~ ^[0-9]+$ ]]; then
    cols="$COLUMNS"
  elif command -v tput >/dev/null 2>&1; then
    cols="$(tput cols 2>/dev/null || echo 80)"
  fi
  [[ "$cols" =~ ^[0-9]+$ ]] || cols=80
  if (( cols > 120 )); then cols=120; elif (( cols < 76 )); then cols=76; fi
  printf '%s' "$cols"
}

adm_box_top() { # $1=esquina izquierda $2=esquina derecha
  local s="$1" i
  for ((i = 0; i < ADM_BOX_INNER; i++)); do s+="─"; done
  s+="$2"
  printf '%s%s%s\n' "$ADM_C_BORDER" "$s" "$ADM_C_RESET"
}

adm_box_line() { # $1=texto plano visible $2=mismo texto ya coloreado
  local plain="$1" colored="$2" pad=0
  pad=$((ADM_BOX_INNER - $(adm_visible_width "$plain")))
  if (( pad < 0 )); then pad=0; fi
  adm_spaces "$pad"
  printf '%s│%s%s%s%s│%s\n' "$ADM_C_BORDER" "$ADM_C_RESET" "$colored" "$ADM_SPACES" "$ADM_C_BORDER" "$ADM_C_RESET"
}

adm_box_row() { # $1=etiqueta $2=valor; columna de etiquetas de 19 (Sistema operativo)
  local label="$1" value="$2" vis=0 padn=0 lpad="" plain="" colored=""
  vis="$(adm_visible_width "$label")"
  padn=$((19 - vis))
  if (( padn < 0 )); then padn=0; fi
  adm_spaces "$padn"
  lpad="${label}${ADM_SPACES}"
  plain="  ${lpad} : ${value}"
  colored="  ${ADM_C_LABEL}${lpad}${ADM_C_RESET} : ${ADM_C_VALUE}${value}${ADM_C_RESET}"
  adm_box_line "$plain" "$colored"
}

adm_cpu_percent() {
  if adm_is_preview; then printf 'N/D (%s)' "$(sd_t preview_word)"; return; fi
  [[ -r /proc/stat ]] || { printf 'N/D (no disponible)'; return; }
  local a="" b="" t1="" i1="" t2="" i2="" dt=0 di=0 pct=""
  a="$(awk '/^cpu / {t=0; for (i=2; i<=NF; i++) t+=$i; print t, $5}' /proc/stat 2>/dev/null)" || true
  read -r t1 i1 <<<"$a"
  sleep 0.3 2>/dev/null || sleep 1
  b="$(awk '/^cpu / {t=0; for (i=2; i<=NF; i++) t+=$i; print t, $5}' /proc/stat 2>/dev/null)" || true
  read -r t2 i2 <<<"$b"
  dt=$((t2 - t1)); di=$((i2 - i1))
  if (( dt <= 0 )); then printf 'N/D'; return; fi
  pct="$(awk -v dt="$dt" -v di="$di" 'BEGIN {printf "%.0f", 100*(1-di/dt)}')"
  printf '%s %%' "$pct"
}

adm_systemctl() {
  if command -v timeout >/dev/null 2>&1; then
    timeout 2 systemctl "$@"
  else
    systemctl "$@"
  fi
}

adm_service_state() { # primeras unidades existentes; ON/OFF real o — si no instalada
  local unit st="—"
  command -v systemctl >/dev/null 2>&1 || { printf '%s' "$st"; return; }
  for unit in "$@"; do
    if adm_systemctl cat "$unit" >/dev/null 2>&1; then
      if adm_systemctl is-active --quiet "$unit"; then st="ON"; else st="OFF"; fi
      break
    fi
  done
  printf '%s' "$st"
}

adm_svc_segment() { # $1=etiqueta $2=estado interno $3=ancho de columna; deja ADM_SVC_PLAIN/COLORED
  local label="$1" state="$2" width="$3" plain_seg="" colored_seg="" disp="" pad=0
  disp="$(adm_estado_es "$state")"
  plain_seg="${label} : ${disp}"
  pad=$((width - $(adm_visible_width "$plain_seg")))
  if (( pad < 0 )); then pad=0; fi
  adm_spaces "$pad"
  case "$state" in
    ON)  colored_seg="${ADM_C_LABEL}${label}${ADM_C_RESET} : ${ADM_C_ON}${disp}${ADM_C_RESET}" ;;
    OFF) colored_seg="${ADM_C_LABEL}${label}${ADM_C_RESET} : ${ADM_C_OFF}${disp}${ADM_C_RESET}" ;;
    *)   colored_seg="${ADM_C_LABEL}${label}${ADM_C_RESET} : ${ADM_C_UNK}${disp}${ADM_C_RESET}" ;;
  esac
  ADM_SVC_PLAIN="${plain_seg}${ADM_SPACES}"
  ADM_SVC_COLORED="${colored_seg}${ADM_SPACES}"
}

# ── Protocolos: conteo/lista/altas/bajas sobre las configs reales ──
# Xray: /etc/socksdeck-xray/config.json (SocksDeck) o /etc/xray/config.json
# (autoscript). Sing-box: /etc/socksdeck-sing-box/config.json o
# /etc/sing-box/config.json. Trojan-Go: /etc/trojan-go/config.json.
# VLESS en SocksDeck se aplica por el socket privilegiado protocolctl
# (apply-xray-vless); el resto edita el JSON con backup, validación del
# motor (xray -test / sing-box check) y rollback si el reinicio falla.
adm_proto_py() { # count|list|apply <vmess|vless|trojan>; apply usa ADM_ACTION/NAME/CRED/PORT
  local pybin=""
  if command -v python3 >/dev/null 2>&1 && python3 -c 'pass' >/dev/null 2>&1; then pybin="python3";
  elif command -v python >/dev/null 2>&1; then pybin="python";
  else return 127; fi
  "$pybin" - "$@" <<'PYEOF'
import json, os, shutil, socket, subprocess, sys, time
mode = sys.argv[1] if len(sys.argv) > 1 else "count"
proto = (sys.argv[2] if len(sys.argv) > 2 else "").lower()
XRAY_CANDS = ["/etc/socksdeck-xray/config.json", "/etc/xray/config.json", "/usr/local/etc/xray/config.json"]
SB_CANDS = ["/etc/socksdeck-sing-box/config.json", "/etc/sing-box/config.json", "/usr/local/etc/sing-box/config.json"]
TG_CANDS = ["/etc/trojan-go/config.json", "/usr/local/etc/trojango/config.json"]
SOCK = "/run/socksdeck-protocolctl.sock"
XRAY_SOCK_CFG = "/etc/socksdeck-xray/config.json"

def load(p):
    try:
        with open(p, encoding="utf-8") as fh:
            return json.load(fh)
    except Exception:
        return None

def client_list(ib):
    s = ib.get("settings") if isinstance(ib, dict) else None
    if isinstance(s, dict):
        for k in ("clients", "users"):
            if isinstance(s.get(k), list):
                return s[k], s, k
    if isinstance(ib, dict) and isinstance(ib.get("users"), list):
        return ib["users"], ib, "users"
    return None, None, None

def iter_entries():
    out = []
    for p in XRAY_CANDS:
        d = load(p)
        if not isinstance(d, dict):
            continue
        for ib in d.get("inbounds") or []:
            if isinstance(ib, dict) and str(ib.get("protocol", "")).lower() == proto:
                cl, _, _ = client_list(ib)
                for e in (cl or []):
                    if isinstance(e, dict):
                        out.append(("xray", p, e))
    for p in SB_CANDS:
        d = load(p)
        if not isinstance(d, dict):
            continue
        for ib in d.get("inbounds") or []:
            if not isinstance(ib, dict):
                continue
            typ = str(ib.get("type") or ib.get("protocol") or "").lower()
            if typ == proto and isinstance(ib.get("users"), list):
                for e in ib["users"]:
                    if isinstance(e, dict):
                        out.append(("singbox", p, e))
    if proto == "trojan":
        for p in TG_CANDS:
            d = load(p)
            if isinstance(d, dict) and isinstance(d.get("password"), list):
                for pw in d["password"]:
                    out.append(("trojango", p, {"password": str(pw)}))
    return out

def entry_name(e):
    return str(e.get("email") or e.get("name") or e.get("id") or e.get("password") or "-")

def entry_cred(e):
    if proto == "trojan":
        return str(e.get("password") or e.get("id") or "")
    return str(e.get("id") or e.get("uuid") or e.get("password") or "")

if mode == "count":
    print(len(iter_entries()))
    sys.exit(0)
if mode == "list":
    for kind, p, e in iter_entries():
        print("%s\t%s\t%s" % (entry_name(e), entry_cred(e), p))
    sys.exit(0)
if mode != "apply":
    print("modo no soportado: " + mode, file=sys.stderr)
    sys.exit(2)

action = os.environ.get("ADM_ACTION", "").lower()
name = os.environ.get("ADM_NAME", "").strip()
cred = os.environ.get("ADM_CRED", "").strip()
try:
    port = int(os.environ.get("ADM_PORT", "10000"))
except Exception:
    port = 10000

def fail(msg, code):
    print("ERR " + msg, file=sys.stderr)
    sys.exit(code)

def socket_apply():
    d = load(XRAY_SOCK_CFG) or {}
    clients = []
    for ib in d.get("inbounds") or []:
        if isinstance(ib, dict) and str(ib.get("protocol", "")).lower() == "vless":
            cl, _, _ = client_list(ib)
            for e in (cl or []):
                if isinstance(e, dict) and e.get("id") and e.get("email"):
                    clients.append({"id": str(e["id"]), "email": str(e["email"])})
    if action == "add":
        if any(c["email"] == name for c in clients):
            fail("cliente_ya_existe", 2)
        clients.append({"id": cred, "email": name})
    elif action == "del":
        before = len(clients)
        clients = [c for c in clients if c["email"] != name]
        if len(clients) == before:
            fail("cliente_no_encontrado", 2)
    else:
        fail("accion_no_valida", 2)
    payload = json.dumps({"operation": "apply-xray-vless", "clients": clients}).encode() + b"\n"
    cli = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    cli.settimeout(30)
    cli.connect(SOCK)
    cli.sendall(payload)
    resp = b""
    while not resp.endswith(b"\n"):
        chunk = cli.recv(4096)
        if not chunk:
            break
        resp += chunk
    cli.close()
    res = json.loads(resp.decode("utf-8") or "{}")
    if not res.get("ok"):
        fail("protocolctl_" + str(res.get("error", "error")), 3)
    print("OK %s %s %s socksdeck-xray.service (via protocolctl)" % (proto, name, cred if action == "add" else "-"))

def find_xray():
    for p in XRAY_CANDS:
        d = load(p)
        if not isinstance(d, dict):
            continue
        for ib in d.get("inbounds") or []:
            if isinstance(ib, dict) and str(ib.get("protocol", "")).lower() == proto:
                return p, d, ib
    return None

def find_singbox():
    for p in SB_CANDS:
        d = load(p)
        if not isinstance(d, dict):
            continue
        for ib in d.get("inbounds") or []:
            if not isinstance(ib, dict):
                continue
            typ = str(ib.get("type") or ib.get("protocol") or "").lower()
            if typ == proto:
                return p, d, ib
    return None

def save(path, data, kind):
    backup = ""
    mode_bits = 0o644
    if os.path.exists(path):
        mode_bits = os.stat(path).st_mode & 0o777
        backup = path + ".bak-" + time.strftime("%Y%m%d%H%M%S")
        shutil.copy2(path, backup)
    parent = os.path.dirname(path)
    if parent:
        os.makedirs(parent, exist_ok=True)
    tmp = path + ".tmp-adm"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(data, fh, indent=2)
        fh.write("\n")
    os.chmod(tmp, mode_bits)
    os.replace(tmp, path)
    def restore():
        if backup:
            shutil.copy2(backup, path)
    valid = True
    if kind == "xray":
        b = shutil.which("xray") or ("/usr/local/bin/xray" if os.path.exists("/usr/local/bin/xray") else "")
        if b:
            valid = subprocess.run([b, "run", "-test", "-config", path], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
    elif kind == "singbox":
        b = shutil.which("sing-box") or ("/usr/local/bin/sing-box" if os.path.exists("/usr/local/bin/sing-box") else "")
        if b:
            valid = subprocess.run([b, "check", "-c", path], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
    if not valid:
        restore()
        fail("config_invalida_rollback_ok", 3)
    if path.startswith("/etc/socksdeck-xray"):
        unit = "socksdeck-xray.service"
    elif path.startswith("/etc/socksdeck-sing-box"):
        unit = "socksdeck-sing-box.service"
    elif kind == "xray":
        unit = "xray.service"
    elif kind == "singbox":
        unit = "sing-box.service"
    else:
        unit = "trojan-go.service"
    exists = False
    if shutil.which("systemctl"):
        exists = subprocess.run(["systemctl", "cat", unit], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0
    if exists:
        if subprocess.run(["systemctl", "restart", unit], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode != 0:
            restore()
            subprocess.run(["systemctl", "restart", unit], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            fail("reinicio_fallido_rollback_ok", 4)
    print("OK %s %s %s %s (%s)" % (proto, name, cred if action == "add" else "-", path, unit if exists else "sin servicio"))

if action not in ("add", "del"):
    fail("accion_no_valida", 2)
if not name:
    fail("nombre_requerido", 2)
if action == "add" and not cred:
    fail("credencial_requerida", 2)
if proto == "vless" and os.path.exists(SOCK) and os.path.exists(XRAY_SOCK_CFG):
    socket_apply()
    sys.exit(0)

target = find_xray()
if target:
    p, d, ib = target
    cl, parent, key = client_list(ib)
    if cl is None:
        ib.setdefault("settings", {})
        parent = ib["settings"]
        cl = []
        parent["clients"] = cl
        key = "clients"
    if action == "add":
        if any(entry_name(e) == name for e in cl if isinstance(e, dict)):
            fail("cliente_ya_existe", 2)
        new = {"password": cred, "email": name} if proto == "trojan" else {"id": cred, "email": name}
        if proto != "trojan" and cl and isinstance(cl[0], dict) and cl[0].get("flow"):
            new["flow"] = cl[0]["flow"]
        cl.append(new)
        save(p, d, "xray")
        sys.exit(0)
    before = len(cl)
    filtered = [e for e in cl if not (isinstance(e, dict) and (entry_name(e) == name or str(e.get("password", "")) == name))]
    if len(filtered) != before:
        parent[key] = filtered
        save(p, d, "xray")
        sys.exit(0)
    # No estaba en Xray: seguir buscando en sing-box / trojan-go.

target = find_singbox()
if target:
    p, d, ib = target
    users = ib.setdefault("users", [])
    if action == "add":
        if any(str(e.get("name", "")) == name for e in users if isinstance(e, dict)):
            fail("cliente_ya_existe", 2)
        users.append({"name": name, "password": cred} if proto == "trojan" else {"name": name, "uuid": cred})
        save(p, d, "singbox")
        sys.exit(0)
    before = len(users)
    filtered_sb = [e for e in users if not (isinstance(e, dict) and (str(e.get("name", "")) == name or str(e.get("password", "")) == name or str(e.get("uuid", "")) == name))]
    if len(filtered_sb) != before:
        ib["users"] = filtered_sb
        save(p, d, "singbox")
        sys.exit(0)
    # No estaba en sing-box: seguir buscando en trojan-go.

if proto == "trojan":
    for p in TG_CANDS:
        d = load(p)
        if isinstance(d, dict) and isinstance(d.get("password"), list):
            if action == "add":
                if cred in [str(x) for x in d["password"]]:
                    fail("cliente_ya_existe", 2)
                d["password"].append(cred)
            else:
                if name in [str(x) for x in d["password"]]:
                    d["password"] = [x for x in d["password"] if str(x) != name]
                    save(p, d, "trojango")
                    sys.exit(0)

if action != "add":
    fail("cliente_no_encontrado", 2)

path = "/etc/xray/config.json"
d = load(path)
if not isinstance(d, dict):
    d = {"inbounds": [], "outbounds": [{"protocol": "freedom", "tag": "direct"}]}
d.setdefault("inbounds", [])
ib = {"listen": "0.0.0.0", "port": port, "protocol": proto, "settings": {"clients": []}, "streamSettings": {"network": "tcp"}}
d["inbounds"].append(ib)
ib["settings"]["clients"].append({"password": cred, "email": name} if proto == "trojan" else {"id": cred, "email": name})
save(path, d, "xray")
PYEOF
}

adm_count_ssh_accounts() {
  if [[ -r /etc/passwd ]]; then
    awk -F: '$3>=1000 && $3<60000 && $7 !~ /(nologin|false)$/ {c++} END {print c+0}' /etc/passwd 2>/dev/null || printf '—'
  else
    printf '—'
  fi
}

adm_count_protocol() { # $1=vmess|vless|trojan; — si no hay config de motor
  local proto="$1" cfg="" exists=0 count=""
  for cfg in /etc/socksdeck-xray/config.json /etc/xray/config.json /usr/local/etc/xray/config.json \
             /etc/socksdeck-sing-box/config.json /etc/sing-box/config.json /usr/local/etc/sing-box/config.json; do
    if [[ -r "$cfg" ]]; then exists=1; fi
  done
  if [[ "$proto" == "trojan" ]]; then
    for cfg in /etc/trojan-go/config.json /usr/local/etc/trojango/config.json; do
      if [[ -r "$cfg" ]]; then exists=1; fi
    done
  fi
  if (( exists == 0 )); then printf '—'; return; fi
  count="$(adm_proto_py count "$proto" 2>/dev/null)" || count=""
  if [[ "$count" =~ ^[0-9]+$ ]]; then printf '%s' "$count"; else printf '0'; fi
}

adm_trojan_state() {
  local st="" xray_st=""
  st="$(adm_service_state trojan-go.service trojan.service socksdeck-trojan.service)"
  if [[ "$st" != "—" ]]; then printf '%s' "$st"; return; fi
  xray_st="$(adm_service_state socksdeck-xray.service xray.service)"
  if [[ "$xray_st" == "ON" && "$(adm_count_protocol trojan)" != "0" && "$(adm_count_protocol trojan)" != "—" ]]; then
    printf 'ON'; return
  fi
  if [[ "$xray_st" == "ON" ]]; then printf 'OFF'; return; fi
  printf '—'
}

adm_ssh_ws_state() {
  local st="" proxy_st=""
  st="$(adm_service_state socksdeck-ssh-ws.service ssh-ws.service)"
  if [[ "$st" != "—" ]]; then printf '%s' "$st"; return; fi
  if grep -RqsE 'ssh-ws|/ssh["'\'']' /etc/socksdeck-xray /etc/xray /etc/socksdeck-sing-box /etc/sing-box /etc/caddy /etc/nginx 2>/dev/null; then
    proxy_st="$(adm_service_state socksdeck-xray.service xray.service socksdeck-sing-box.service sing-box.service caddy.service nginx.service)"
    if [[ "$proxy_st" == "ON" ]]; then printf 'ON'; else printf 'OFF'; fi
    return
  fi
  printf '—'
}

adm_protocol_counters_box() {
  local ssh_c="" vmess_c="" vless_c="" trojan_c=""
  local plain="" colored="" seg="" vis=0 padn=0 leftn=0 rightn=0 lsp="" rsp="" segw=18
  segw=$(( (ADM_BOX_INNER - 2) / 4 ))
  if (( segw < 18 )); then segw=18; fi
  ssh_c="$(adm_count_ssh_accounts)"; vmess_c="$(adm_count_protocol vmess)"
  vless_c="$(adm_count_protocol vless)"; trojan_c="$(adm_count_protocol trojan)"
  adm_box_top "┌" "┐"
  plain="  "; colored="  "
  for seg in "SSH" "VMESS" "VLESS" "TROJAN"; do
    vis="$(adm_visible_width "$seg")"
    padn=$((segw - vis)); if (( padn < 0 )); then padn=0; fi
    leftn=$((padn / 2)); rightn=$((padn - leftn))
    adm_spaces "$leftn"; lsp="$ADM_SPACES"
    adm_spaces "$rightn"; rsp="$ADM_SPACES"
    plain+="${lsp}${seg}${rsp}"; colored+="${lsp}${ADM_C_NUM}${seg}${ADM_C_RESET}${rsp}"
  done
  adm_box_line "$plain" "$colored"
  plain="  "; colored="  "
  for seg in "$ssh_c" "$vmess_c" "$vless_c" "$trojan_c"; do
    vis="$(adm_visible_width "$seg")"
    padn=$((segw - vis)); if (( padn < 0 )); then padn=0; fi
    leftn=$((padn / 2)); rightn=$((padn - leftn))
    adm_spaces "$leftn"; lsp="$ADM_SPACES"
    adm_spaces "$rightn"; rsp="$ADM_SPACES"
    plain+="${lsp}${seg}${rsp}"; colored+="${lsp}${ADM_C_LABEL}${seg}${ADM_C_RESET}${rsp}"
  done
  adm_box_line "$plain" "$colored"
  adm_box_top "└" "┘"
}

adm_services_box() {
  local plain="  " colored="  " st="" segw=18
  segw=$(( (ADM_BOX_INNER - 2) / 4 ))
  if (( segw < 18 )); then segw=18; fi
  adm_box_top "┌" "┐"
  st="$(adm_service_state ssh.service sshd.service)"; adm_svc_segment "SSH" "$st" "$segw"; plain+="$ADM_SVC_PLAIN"; colored+="$ADM_SVC_COLORED"
  st="$(adm_service_state nginx.service)"; adm_svc_segment "NGINX" "$st" "$segw"; plain+="$ADM_SVC_PLAIN"; colored+="$ADM_SVC_COLORED"
  st="$(adm_service_state socksdeck-xray.service xray.service)"; adm_svc_segment "XRAY" "$st" "$segw"; plain+="$ADM_SVC_PLAIN"; colored+="$ADM_SVC_COLORED"
  st="$(adm_trojan_state)"; adm_svc_segment "TROJAN" "$st" "$segw"; plain+="$ADM_SVC_PLAIN"; colored+="$ADM_SVC_COLORED"
  adm_box_line "$plain" "$colored"
  plain="  "; colored="  "
  st="$(adm_service_state stunnel4.service stunnel.service)"; adm_svc_segment "STUNNEL" "$st" "$segw"; plain+="$ADM_SVC_PLAIN"; colored+="$ADM_SVC_COLORED"
  st="$(adm_service_state dropbear.service)"; adm_svc_segment "DROPBEAR" "$st" "$segw"; plain+="$ADM_SVC_PLAIN"; colored+="$ADM_SVC_COLORED"
  st="$(adm_ssh_ws_state)"; adm_svc_segment "SSH-WS" "$st" "$segw"; plain+="$ADM_SVC_PLAIN"; colored+="$ADM_SVC_COLORED"
  st="$(adm_service_state socksdeck-api.service)"; adm_svc_segment "API" "$st" "$segw"; plain+="$ADM_SVC_PLAIN"; colored+="$ADM_SVC_COLORED"
  adm_box_line "$plain" "$colored"
  adm_box_top "└" "┘"
}

# ── DOMAIN / CLOUDFLARE / NS: ficheros, env del panel y Caddyfile ──
adm_first_line_file() {
  local f="" v=""
  for f in "$@"; do
    if [[ -r "$f" ]]; then
      v="$(head -n 1 "$f" 2>/dev/null | tr -d '\r')" || true
      if [[ -n "$v" ]]; then printf '%s' "$v"; return; fi
    fi
  done
}

adm_domain_value() {
  local v=""
  if [[ -n "${SOCKSDECK_DOMAIN:-}" ]]; then printf '%s' "$SOCKSDECK_DOMAIN"; return; fi
  v="$(adm_first_line_file /etc/socksdeck/domain)"
  if [[ -n "$v" ]]; then printf '%s' "$v"; return; fi
  if [[ -r /etc/socksdeck/control-plane.env ]]; then
    v="$(sed -n 's/.*SocksDeck__PublicHost="\([^"]*\)".*/\1/p' /etc/socksdeck/control-plane.env 2>/dev/null | head -n 1)"
    if [[ -n "$v" ]]; then printf '%s' "$v"; return; fi
  fi
  if [[ -r /etc/caddy/socksdeck.Caddyfile ]]; then
    v="$(awk 'NF && $1 !~ /^#/ {print $1; exit}' /etc/caddy/socksdeck.Caddyfile 2>/dev/null)"
    if [[ -n "$v" ]]; then printf '%s' "$v"; return; fi
  fi
  hostname -f 2>/dev/null || hostname 2>/dev/null || printf 'N/D'
}

adm_cf_ns_domain() { # $1=prefijo (flare|ns) $2=dominio; ws-TOKEN.resto -> prefijo-TOKEN.resto
  local prefix="$1" domain="$2" first="" rest=""
  if [[ -z "$domain" || "$domain" == "N/D" || "$domain" != *.* ]]; then printf 'N/D'; return; fi
  first="${domain%%.*}"; rest="${domain#*.}"
  if [[ "$first" == *-* ]]; then
    printf '%s-%s.%s' "$prefix" "${first#*-}" "$rest"
  else
    printf '%s.%s' "$prefix" "$domain"
  fi
}

adm_cloudflare_domain() {
  local v=""
  if [[ -n "${SOCKSDECK_CLOUDFLARE_DOMAIN:-}" ]]; then printf '%s' "$SOCKSDECK_CLOUDFLARE_DOMAIN"; return; fi
  v="$(adm_first_line_file /etc/socksdeck/cloudflare-domain)"
  if [[ -n "$v" ]]; then printf '%s' "$v"; return; fi
  adm_cf_ns_domain "flare" "${1:-}"
}

adm_ns_domain() {
  local v=""
  if [[ -n "${SOCKSDECK_NS_DOMAIN:-}" ]]; then printf '%s' "$SOCKSDECK_NS_DOMAIN"; return; fi
  v="$(adm_first_line_file /etc/socksdeck/ns-domain)"
  if [[ -n "$v" ]]; then printf '%s' "$v"; return; fi
  adm_cf_ns_domain "ns" "${1:-}"
}

# ── REBOOT programado (cron del host) ─────────────────────────────
adm_reboot_time() {
  local f="" line="" minute="" hour=""
  for f in /etc/cron.d/socksdeck-reboot /etc/crontab /etc/cron.d/*; do
    if [[ ! -r "$f" ]]; then continue; fi
    while IFS= read -r line || [[ -n "$line" ]]; do
      case "$line" in '#'*) continue ;; "") continue ;; esac
      if [[ "$line" =~ (reboot|shutdown[[:space:]]+(-r|--reboot)|systemctl[[:space:]]+reboot) ]]; then
        minute="$(awk '{print $1}' <<<"$line")"
        hour="$(awk '{print $2}' <<<"$line")"
        if [[ "$minute" =~ ^[0-9]+$ && "$hour" =~ ^[0-9]+$ ]]; then
          printf '%02d:%02d' "$((10#$hour))" "$((10#$minute))"
        else
          printf '%s:%s' "$hour" "$minute"
        fi
        return
      fi
    done < "$f"
  done
  if command -v crontab >/dev/null 2>&1; then
    line="$(crontab -l 2>/dev/null | grep -E 'reboot|shutdown' | head -n 1)" || true
    if [[ -n "$line" ]]; then
      minute="$(awk '{print $1}' <<<"$line")"
      hour="$(awk '{print $2}' <<<"$line")"
      if [[ "$minute" =~ ^[0-9]+$ && "$hour" =~ ^[0-9]+$ ]]; then
        printf '%02d:%02d' "$((10#$hour))" "$((10#$minute))"
      else
        printf '%s:%s' "$hour" "$minute"
      fi
    fi
  fi
}

adm_reboot_display() {
  local t="" h="" h12=0 ampm=""
  t="$(adm_reboot_time)"
  if [[ -z "$t" ]]; then printf 'N/D'; return; fi
  if [[ "$t" =~ ^([0-9]{2}):([0-9]{2})$ ]]; then
    h=$((10#${BASH_REMATCH[1]}))
    h12=$((h % 12)); if (( h12 == 0 )); then h12=12; fi
    if (( h >= 12 )); then ampm="p.m"; else ampm="a.m"; fi
    printf "%s ( It's %s %s )" "$t" "$h12" "$ampm"
  else
    printf '%s' "$t"
  fi
}

# ── Licencia: /root/.adm/estado.json (plan/expires) + ajuste manual ──
adm_estado_field() { # $1=campo JSON en /root/.adm/estado.json
  local field="$1" v=""
  if [[ -r /root/.adm/estado.json ]]; then
    v="$(sed -n "s/.*\"$field\"[[:space:]]*:[[:space:]]*\"\([^\"]*\)\".*/\1/p" /root/.adm/estado.json 2>/dev/null | head -n 1)"
  fi
  printf '%s' "$v"
}

adm_license_expires_raw() {
  local v=""
  if [[ -n "${SOCKSDECK_LICENSE_EXPIRY:-}" ]]; then printf '%s' "$SOCKSDECK_LICENSE_EXPIRY"; return; fi
  if [[ -r /root/.adm/estado.json ]] && grep -qsE '"expires"[[:space:]]*:[[:space:]]*null' /root/.adm/estado.json; then
    printf '%s' "$(sd_t no_expiry)"; return
  fi
  v="$(adm_estado_field expires)"
  if [[ -n "$v" ]]; then printf '%s' "$v"; return; fi
  adm_first_line_file /etc/socksdeck/license-expiry /etc/socksdeck/expiry
}

adm_expiry_in() {
  local raw="" exp=0 now=0 days=0
  raw="$(adm_license_expires_raw)"
  if [[ -z "$raw" ]]; then printf 'N/D'; return; fi
  case "$raw" in
    null|NULL|Sin\ caducidad|sin\ caducidad|never|No\ expiry|no\ expiry|Sem\ validade|sem\ validade) printf '%s' "$(sd_t no_expiry)"; return ;;
  esac
  if [[ "$raw" =~ ^[0-9]+$ ]]; then printf "$(sd_t expires_days)" "$raw"; return; fi
  if [[ "$raw" == *"días"* || "$raw" == *"dias"* || "$raw" == *"Days"* || "$raw" == *"days"* ]]; then
    printf '%s' "$raw"; return
  fi
  exp="$(date -d "$raw" +%s 2>/dev/null)" || exp=""
  if [[ -z "$exp" ]]; then printf '%s' "$raw"; return; fi
  now="$(date +%s 2>/dev/null)" || now=0
  days=$(( (exp - now) / 86400 ))
  if (( days >= 0 )); then printf "$(sd_t expires_days)" "$days"; else printf "$(sd_t expired_days)" "$((-days))"; fi
}

adm_license_user() {
  local v="" field=""
  if [[ -n "${SOCKSDECK_LICENSE_USER:-}" ]]; then printf '%s' "$SOCKSDECK_LICENSE_USER"; return; fi
  v="$(adm_first_line_file /etc/socksdeck/license-user)"
  if [[ -n "$v" ]]; then printf '%s' "$v"; return; fi
  for field in user usuario owner cliente; do
    v="$(adm_estado_field "$field")"
    if [[ -n "$v" ]]; then printf '%s' "$v"; return; fi
  done
  printf '%s@%s' "${SUDO_USER:-${USER:-$(id -un 2>/dev/null || printf 'N/D')}}" "$(hostname 2>/dev/null || printf 'N/D')"
}

adm_print_banner() {
  local -a art=(
    '  ____             _        ____            _    '
    ' / ___|  ___   ___| | _____|  _ \  ___  ___| | __'
    ' \___ \ / _ \ / __| |/ / __| | | |/ _ \/ __| |/ /'
    '  ___) | (_) | (__|   <\__ \ |_| |  __/ (__|   < '
    ' |____/ \___/ \___|_|\_\___/____/ \___|\___|_|\_\'
    '          VPS ADM · Joel DLC/KodexDev           '
  )
  local line w pad
  for line in "${art[@]}"; do
    w="$(adm_visible_width "$line")"
    pad=$(( (ADM_BOX_W - w) / 2 ))
    (( pad < 0 )) && pad=0
    adm_spaces "$pad"
    printf '%s%s%s%s\n' "$ADM_SPACES" "$ADM_C_LABEL" "$line" "$ADM_C_RESET"
  done
}

adm_main_header() {
  ADM_BOX_W="$(adm_box_width)"
  ADM_BOX_INNER=$((ADM_BOX_W - 2))
  local os="N/D" cpu="N/D" domain="N/D" cloudflare="N/D" ns="N/D" reboot="N/D" host_s="N/D" ram="N/D" swap="N/D"
  local disk="N/D" ip="N/D" up="N/D" load="N/D" title="SocksDeck - VPS ADM - Dev: Joel DLC/KodexDev"
  local left_pad=0 spaces="" title_plain="" title_colored="" preview_na="N/D ($(sd_t preview_word))"
  if [[ -r /etc/os-release ]]; then
    os="$( ( . /etc/os-release; printf '%s' "${PRETTY_NAME:-}" ) 2>/dev/null )" || true
  fi
  if [[ -z "$os" ]]; then os="$(uname -s 2>/dev/null || printf 'N/D')"; fi
  os="${os} ( $(uname -m 2>/dev/null || printf '?') )"
  cpu="$(adm_cpu_percent)"
  domain="$(adm_domain_value)"
  cloudflare="$(adm_cloudflare_domain "$domain")"
  ns="$(adm_ns_domain "$domain")"
  reboot="$(adm_reboot_display)"
  host_s="$(hostname 2>/dev/null || printf 'N/D')"
  if command -v free >/dev/null 2>&1; then
    ram="$(free -m 2>/dev/null | awk '/^Mem:/ {printf "%s MB / %s MB", $3, $2}')" || true
    swap="$(free -m 2>/dev/null | awk '/^Swap:/ {printf "%s MB / %s MB", $3, $2}')" || true
    if [[ -z "$ram" ]]; then ram="N/D"; fi
    if [[ -z "$swap" ]]; then swap="N/D"; fi
  fi
  if command -v df >/dev/null 2>&1; then
    disk="$(df -hP / 2>/dev/null | awk 'NR==2 {printf "%s / %s (%s)", $3, $2, $5}')" || true
    if [[ -z "$disk" ]]; then disk="N/D"; fi
  fi
  if command -v hostname >/dev/null 2>&1; then
    ip="$(hostname -I 2>/dev/null | awk '{print $1}')" || true
    if [[ -z "$ip" ]]; then ip="N/D"; fi
  fi
  if command -v uptime >/dev/null 2>&1; then
    up="$(uptime -p 2>/dev/null | sed 's/^up //')" || true
    if [[ -z "$up" ]]; then up="N/D"; fi
  fi
  if adm_is_preview; then
    load="$preview_na"
  elif [[ -r /proc/loadavg ]]; then
    load="$(awk '{printf "%s %s %s", $1, $2, $3}' /proc/loadavg 2>/dev/null)" || true
    if [[ -z "$load" ]]; then load="$(sd_t query_failed)"; fi
  else
    load="N/D ($(sd_t no_available))"
  fi
  if adm_is_preview; then
    if [[ "$ram" == "N/D" ]]; then ram="$preview_na"; fi
    if [[ "$swap" == "N/D" ]]; then swap="$preview_na"; fi
    if [[ "$up" == "N/D" ]]; then up="$preview_na"; fi
    if [[ "$ip" == "N/D" ]]; then ip="$preview_na"; fi
    if [[ "$os" == "N/D ("* ]]; then os="${os/N\/D/$preview_na}"; fi
  fi
  left_pad=$(( (ADM_BOX_INNER - $(adm_visible_width "$title")) / 2 ))
  if (( left_pad < 0 )); then left_pad=0; fi
  printf -v spaces '%*s' "$left_pad" ''
  title_plain="${spaces}${title}"
  title_colored="${spaces}${ADM_C_UNDER}${ADM_C_LABEL}${title}${ADM_C_RESET}"
  printf '\n%s>> %s%s\n' "$ADM_C_PROMPT" "$(sd_t access_terminal)" "$ADM_C_RESET"
  adm_print_banner
  adm_box_top "┌" "┐"
  adm_box_row "$(sd_t os_label)" "$os"
  adm_box_row "CPU" "$cpu"
  adm_box_row "$(sd_t domain_label)" "$domain"
  adm_box_row "CLOUDFLARE" "$cloudflare"
  adm_box_row "NS" "$ns"
  adm_box_row "RAM" "$ram"
  adm_box_row "SWAP RAM" "$swap"
  adm_box_row "IP VPS" "$ip"
  adm_box_row "$(sd_t disk_label)" "$disk"
  adm_box_row "$(sd_t reboot_label)" "$reboot"
  adm_box_row "$(sd_t uptime_label)" "$up"
  adm_box_row "$(sd_t load_label)" "$load"
  adm_box_row "$(sd_t developer_label)" "Joel DLC/KodexDev"
  adm_box_top "└" "┘"
  printf '\n%s>> %s%s\n' "$ADM_C_PROMPT" "$(sd_t system_word)" "$ADM_C_RESET"
  adm_protocol_counters_box
  printf '\n'
  adm_services_box
}

ADM_MENU_COLORED=""
adm_menu_colored() { # $1=entrada visible -> ADM_MENU_COLORED ("[01] SSH [Menú]" o "1) texto")
  local plain="$1" num="" label="" suffix=""
  ADM_MENU_COLORED=""
  if [[ "$plain" == \[* ]]; then
    num="${plain%%]*}]"
    label="${plain#*]}"; label="${label# }"
    suffix=""
    if [[ "$label" == *"[Menú]" ]]; then suffix=" [Menú]"; label="${label% \[Menú\]}"; fi
    ADM_MENU_COLORED="${ADM_C_NUM}${num}${ADM_C_RESET} ${ADM_C_MENU}${label}${ADM_C_RESET}"
    if [[ -n "$suffix" ]]; then ADM_MENU_COLORED+=" ${ADM_C_NUM}[Menú]${ADM_C_RESET}"; fi
  else
    num="${plain%%)*})"
    label="${plain#*)}"; label="${label# }"
    ADM_MENU_COLORED="${ADM_C_NUM}${num}${ADM_C_RESET} ${ADM_C_MENU}${label}${ADM_C_RESET}"
  fi
}

adm_menu_pair() { # $1=entrada izquierda $2=entrada derecha (vacía = sin columna derecha)
  local left_plain="$1" right_plain="${2:-}"
  local left_colored="" right_colored="" plain="" colored="" pad=0 colw=38
  adm_menu_colored "$left_plain"; left_colored="$ADM_MENU_COLORED"
  if [[ -n "$right_plain" ]]; then
    adm_menu_colored "$right_plain"; right_colored="$ADM_MENU_COLORED"
  fi
  colw=$((ADM_BOX_INNER / 2 - 1))
  if (( colw < 34 )); then colw=34; fi
  pad=$((colw - $(adm_visible_width "$left_plain")))
  if (( pad < 2 )); then pad=2; fi
  adm_spaces "$pad"
  plain="  ${left_plain}${ADM_SPACES}${right_plain}"
  colored="  ${left_colored}${ADM_SPACES}${right_colored}"
  adm_box_line "$plain" "$colored"
}

adm_main_menu_box() {
  adm_box_top "┌" "┐"
  adm_box_line "  $(sd_t main_menu_title)" "  ${ADM_C_LABEL}$(sd_t main_menu_title)${ADM_C_RESET}"
  adm_menu_pair "[01] SSH [$(sd_t menu_word)]" "[08] $(sd_t add_domain_label) [$(sd_t menu_word)]"
  adm_menu_pair "[02] VMESS [$(sd_t menu_word)]" "[09] $(sd_t running_label) [$(sd_t menu_word)]"
  adm_menu_pair "[03] VLESS [$(sd_t menu_word)]" "[10] $(sd_t ws_port_label) [$(sd_t menu_word)]"
  adm_menu_pair "[04] TROJAN [$(sd_t menu_word)]" "[11] $(sd_t install_bot_label) [$(sd_t menu_word)]"
  adm_menu_pair "[05] $(sd_t settings_label) [$(sd_t menu_word)]" "[12] $(sd_t bandwidth_label) [$(sd_t menu_word)]"
  adm_menu_pair "[06] $(sd_t test_label) [$(sd_t menu_word)]" "[13] $(sd_t theme_label) [$(sd_t menu_word)]"
  adm_menu_pair "[07] $(sd_t backup_label) [$(sd_t menu_word)]" "[14] $(sd_t update_script_label) [$(sd_t menu_word)]"
  adm_box_top "└" "┘"
  printf '\n'
  adm_box_top "┌" "┐"
  adm_box_line "  $(sd_t direct_title)" "  ${ADM_C_LABEL}$(sd_t direct_title)${ADM_C_RESET}"
  adm_menu_pair "1) Estado del ADM y servicios" "6) Módulos VIP-Autoscript"
  adm_menu_pair "2) Actualizar ADM (panel + API)" "7) Optimizar VPS"
  adm_menu_pair "3) Ver logs del ADM" "8) Cambiar clave SSH"
  adm_menu_pair "4) Reiniciar ADM" "9) Prueba de host"
  adm_menu_pair "5) Métodos (aprovisionamiento VPS)" ""
  adm_menu_pair "0) $(sd_t exit_label)" ""
  adm_box_line "  $(sd_t help_line)" "  ${ADM_C_PROMPT}$(sd_t help_line)${ADM_C_RESET}"
  adm_box_top "└" "┘"
}

adm_main_footer() {
  local version="dev" version_display="$(sd_t not_registered)" plan="" user="" expiry="" f=""
  for f in /etc/socksdeck/version /usr/local/share/socksdeck-autoscript/VERSION /var/lib/socksdeck/version; do
    if [[ -r "$f" ]]; then
      version="$(head -n 1 "$f" 2>/dev/null)" || true
      if [[ -n "$version" ]]; then break; fi
      version="dev"
    fi
  done
  plan="$(adm_estado_field plan)"
  if [[ "$version" == "dev" ]]; then
    version_display="$(sd_t not_registered)"
  else
    version_display="$(printf '%s (%s)' "$version" "$(sd_t last_update)")"
  fi
  if [[ -n "$plan" ]]; then version_display="${version_display} (${plan})"; fi
  user="$(adm_license_user)"
  expiry="$(adm_expiry_in)"
  printf '\n'
  adm_box_top "┌" "┐"
  adm_box_row "$(sd_t version_label)" "$version_display"
  adm_box_row "$(sd_t user_label)" "$user"
  adm_box_row "$(sd_t expires_label)" "$expiry"
  adm_box_top "└" "┘"
}

# ── Opción 7: Optimizar VPS (submenú) ─────────────────────────────
adm_optimize_vps() {
  if adm_preview_guard; then adm_wait_enter; return; fi
  while true; do
    clear || true
    printf '\n  OPTIMIZAR VPS\n'
    printf '  =============\n'
    printf '  1) Actualizar paquetes del sistema (apt update + upgrade)\n'
    printf '  2) Instalar paquetes esenciales (wget curl unzip git ufw htop jq ca-certificates gnupg apt-transport-https)\n'
    printf '  3) Limpiar caché de apt\n'
    printf '  4) Ver uso de recursos (cpu, memoria, disco)\n'
    printf '  0) Volver al menú principal\n'
    read -r -p 'Selecciona una opción: ' c
    case "$c" in
      1) apt-get update && apt-get upgrade -y || true; adm_wait_enter ;;
      2) apt-get update && apt-get install -y wget curl unzip git ufw htop jq ca-certificates gnupg apt-transport-https || true; adm_wait_enter ;;
      3) apt-get clean && rm -rf /var/lib/apt/lists/* || true; adm_wait_enter ;;
      4) (df -h && free -h && uptime) || true; adm_wait_enter ;;
      0|q|Q) break ;;
      *) echo 'Opción no válida.'; sleep 1 ;;
    esac
  done
}

# ── Opción 8: Cambiar clave SSH ───────────────────────────────────
adm_change_ssh_key() {
  if adm_preview_guard; then adm_wait_enter; return; fi
  clear || true
  printf '\n  CAMBIAR CLAVE SSH DEL HOST\n'
  printf '  ===========================\n'
  read -r -p '¿Regenerar claves de host SSH? (s/N): ' ans
  if [[ "$ans" =~ ^[Ss]$ ]]; then
    ssh-keygen -A || true
    systemctl restart ssh || systemctl restart sshd || true
    echo 'Claves SSH del host regeneradas y servicio reiniciado.'
  else
    echo 'Operación cancelada.'
  fi
  adm_wait_enter
}

# ── Opción 9: Prueba de host / conectividad ───────────────────────
adm_host_test() {
  clear || true
  printf '\n  PRUEBA DE HOST / CONECTIVIDAD\n'
  printf '  =============================\n'
  printf 'Probando ping a 8.8.8.8...\n'
  ping -c 3 8.8.8.8 || true
  printf '\nProbando HTTPS a 1.1.1.1...\n'
  curl -fsS --max-time 10 https://1.1.1.1 || true
  adm_wait_enter
}

# ── Opción 10: Actualizar sistema operativo (submenú seguro) ──────
adm_update_os() {
  if adm_preview_guard; then adm_wait_enter; return; fi
  while true; do
    clear || true
    printf '\n  ACTUALIZAR SISTEMA OPERATIVO\n'
    printf '  ==============================\n'
    printf '  1) Actualizar paquetes (dist-upgrade)\n'
    printf '  2) Actualización completa (full-upgrade)\n'
    printf '  3) Cambiar a versión previa (downgrade seguro, confirma)\n'
    printf '  4) Reiniciar el sistema\n'
    printf '  0) Volver al menú principal\n'
    read -r -p 'Selecciona una opción: ' c
    case "$c" in
      1)
        echo 'Ejecutando actualización de paquetes...'
        apt-get update && apt-get dist-upgrade -y || true
        adm_wait_enter
        ;;
      2)
        echo 'Ejecutando actualización completa...'
        apt-get update && apt-get full-upgrade -y || true
        adm_wait_enter
        ;;
      3)
        echo '--- Downgrade seguro (requiere intervención manual) ---'
        echo '  1) Respaldar /etc, /var/lib y bases de datos.'
        echo '  2) Desinstalar paquetes específicos si es necesario.'
        echo '  3) Reiniciar y verificar la versión del SO.'
        echo ''
        read -r -p '¿Deseas continuar con el downgrade? (s/N): ' ans
        if [[ "$ans" =~ ^[Ss]$ ]]; then
          echo 'Prepara la copia de seguridad antes de continuar.'
        fi
        adm_wait_enter
        ;;
      4)
        echo 'Reiniciando el sistema...'
        systemctl reboot || reboot || true
        ;;
      0|q|Q) break ;;
      *) echo 'Opción no válida.'; sleep 1 ;;
    esac
  done
}

# ── Opción 11: Formatear VPS (asistente informativo, no destructivo) ─
adm_format_vps() {
  if adm_preview_guard; then adm_wait_enter; return; fi
  clear || true
  printf '\n  FORMATEAR VPS / CAMBIAR DE SISTEMA OPERATIVO\n'
  printf '  =============================================\n'
  printf '\n⚠️  ADVERTENCIA: esta operación borrará TODOS los datos del VPS.\n'
  printf '  No es posible formatear el disco desde el sistema en ejecución.\n'
  printf '  Sigue estos pasos desde el panel de tu proveedor de VPS:\n'
  printf '    1) Respaldar /etc, /var/lib, bases de datos y claves SSH.\n'
  printf '    2) Descargar la imagen ISO del nuevo SO (ver enlaces abajo).\n'
  printf '    3) Formatear / reinstalar desde la consola de gestión del proveedor.\n'
  printf '    4) Reinstalar SocksDeck con deploy/installer/linux/install-standalone.sh\n'
  printf '\n--- Enlaces directos oficiales de ISOs ---\n'
  printf '  Ubuntu Server 22.04 LTS:\n'
  printf '    https://ubuntu.com/download/server/thank-you?iso=ubuntu-22.04.5-live-server-amd64.iso\n'
  printf '  Debian 12:\n'
  printf '    https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/debian-12.x.0-amd64-netinst.iso\n'
  printf '  Windows Server 2022 (evaluación):\n'
  printf '    https://aka.ms/WindowsServer2022Evaluation\n'
  printf '\n'
  read -r -p 'Escribe CONFIRMAR para reconocer que has leído la advertencia: ' confirm
  if [[ "$confirm" == "CONFIRMAR" ]]; then
    echo 'Reconocido. Procede al formateo desde tu proveedor de VPS.'
  else
    echo 'Operación cancelada.'
  fi
  adm_wait_enter
}

# ── Opción 12: Paquetes y herramientas (submenú) ──────────────────
adm_install_packages() {
  if adm_preview_guard; then adm_wait_enter; return; fi
  while true; do
    clear || true
    printf '\n  PAQUETES Y HERRAMIENTAS PARA LA VPS\n'
    printf '  ====================================\n'
    printf '  1) Instalar paquetes base (curl wget unzip git ufw htop jq ca-certificates gnupg apt-transport-https)\n'
    printf '  2) Instalar paquetes de red (ufw openssh-server)\n'
    printf '  3) Ver enlaces directos de ISOs / instaladores (Ubuntu, Debian, Windows Server)\n'
    printf '  0) Volver al menú principal\n'
    read -r -p 'Selecciona una opción: ' c
    case "$c" in
      1)
        apt-get update && apt-get install -y curl wget unzip git ufw htop jq ca-certificates gnupg apt-transport-https || true
        adm_wait_enter
        ;;
      2)
        apt-get install -y ufw openssh-server || true
        adm_wait_enter
        ;;
      3)
        printf '\n--- Enlaces directos oficiales ---\n'
        printf '  Ubuntu Server 22.04 LTS:\n    https://ubuntu.com/download/server/thank-you?iso=ubuntu-22.04.5-live-server-amd64.iso\n'
        printf '  Debian 12:\n    https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/debian-12.x.0-amd64-netinst.iso\n'
        printf '  Windows Server 2022 (evaluación):\n    https://aka.ms/WindowsServer2022Evaluation\n'
        adm_wait_enter
        ;;
      0|q|Q) break ;;
      *) echo 'Opción no válida.'; sleep 1 ;;
    esac
  done
}

# ── Validación, cuentas SSH y trials ──────────────────────────────
adm_valid_dns_name() {
  local v="${1:-}"
  [[ -n "$v" && "${#v}" -le 253 && "$v" =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+$ ]]
}

adm_valid_username() {
  [[ "${1:-}" =~ ^[a-z_][a-z0-9_-]{1,30}$ ]]
}

adm_valid_client_name() {
  [[ "${1:-}" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]{2,111}$ ]]
}

adm_generate_password() {
  local p=""
  if command -v openssl >/dev/null 2>&1; then
    p="$(openssl rand -base64 12 2>/dev/null | tr -d '\n')" || p=""
  fi
  if [[ -z "$p" ]]; then
    p="$(head -c 16 /dev/urandom 2>/dev/null | od -An -tx1 2>/dev/null | tr -d ' \n')" || p=""
  fi
  if [[ -z "$p" ]]; then p="SocksDeck-$(date +%s)"; fi
  printf '%s' "$p"
}

adm_generate_uuid() {
  local u=""
  if [[ -r /proc/sys/kernel/random/uuid ]]; then
    u="$(cat /proc/sys/kernel/random/uuid 2>/dev/null)" || u=""
  fi
  if [[ -z "$u" ]] && command -v uuidgen >/dev/null 2>&1; then
    u="$(uuidgen 2>/dev/null)" || u=""
  fi
  if [[ -z "$u" ]] && command -v python3 >/dev/null 2>&1; then
    u="$(python3 -c 'import uuid; print(uuid.uuid4())' 2>/dev/null)" || u=""
  fi
  if [[ -z "$u" ]] && command -v python >/dev/null 2>&1; then
    u="$(python -c 'import uuid; print(uuid.uuid4())' 2>/dev/null)" || u=""
  fi
  printf '%s' "$u"
}

adm_ssh_expiry_date() { # $1=trial|normal -> YYYY-MM-DD por stdout (prompts a stderr)
  local kind="${1:-normal}" amount="" def="30" unit="days" out=""
  if [[ "$kind" == "trial" ]]; then def="24"; unit="hours"; fi
  read -r -p "Duración en ${unit} (Enter=${def}): " amount || amount=""
  if [[ -z "$amount" ]]; then amount="$def"; fi
  if ! [[ "$amount" =~ ^[0-9]+$ ]] || (( amount < 1 )); then
    echo "Valor no válido: ${amount}" >&2
    return 1
  fi
  out="$(date -d "+${amount} ${unit}" +%F 2>/dev/null)" || out=""
  if [[ -z "$out" ]]; then out="$(date -d "+1 day" +%F 2>/dev/null)" || out=""; fi
  if [[ -z "$out" ]]; then echo "date -d no disponible" >&2; return 1; fi
  printf '%s' "$out"
}

adm_create_ssh_account() { # $1=trial|normal
  if adm_preview_guard; then adm_wait_enter; return; fi
  local kind="${1:-normal}" kind_es="normal" user="" expiry="" pass="" comment="SocksDeck SSH"
  clear || true
  if [[ "$kind" == "trial" ]]; then comment="SocksDeck Prueba"; kind_es="prueba"; fi
  printf '\n  CREAR CUENTA SSH (%s)\n  ========================\n' "$kind_es"
  read -r -p 'Usuario SSH: ' user || user=""
  if ! adm_valid_username "$user"; then
    echo "Usuario no válido (minúsculas, dígitos, _ o -, 2-31 caracteres)."
    adm_wait_enter; return
  fi
  if id "$user" >/dev/null 2>&1; then
    echo "La cuenta ${user} ya existe."
    adm_wait_enter; return
  fi
  if ! expiry="$(adm_ssh_expiry_date "$kind")"; then adm_wait_enter; return; fi
  if ! useradd -m -s /bin/bash -e "$expiry" -c "$comment" "$user"; then
    echo "No se pudo crear la cuenta (¿existe useradd?)."
    adm_wait_enter; return
  fi
  pass="$(adm_generate_password)"
  if ! printf '%s:%s\n' "$user" "$pass" | chpasswd; then
    echo "Cuenta creada pero sin contraseña válida; se bloquea la contraseña."
    passwd -l "$user" >/dev/null 2>&1 || true
    adm_wait_enter; return
  fi
  printf '\n  Cuenta creada\n  Usuario:    %s\n  Contraseña: %s\n  Expira:     %s\n' "$user" "$pass" "$expiry"
  printf '  Guarda la contraseña: se muestra una sola vez.\n'
  adm_wait_enter
}

adm_list_ssh_accounts() { # $1=trial|all
  local mode="${1:-all}" mode_es="todas" list="" u="" exp="" count=0
  clear || true
  if [[ "$mode" == "trial" ]]; then mode_es="prueba"; fi
  printf '\n  CUENTAS SSH (%s)\n  ==================\n' "$mode_es"
  if [[ ! -r /etc/passwd ]]; then
    echo 'No se encontró /etc/passwd.'
    adm_wait_enter; return
  fi
  if [[ "$mode" == "trial" ]]; then
    list="$(awk -F: '$3>=1000 && $3<60000 && $7 !~ /(nologin|false)$/ && $5 ~ /(Trial|Prueba)/ {print $1}' /etc/passwd 2>/dev/null)" || list=""
  else
    list="$(awk -F: '$3>=1000 && $3<60000 && $7 !~ /(nologin|false)$/ {print $1}' /etc/passwd 2>/dev/null)" || list=""
  fi
  if [[ -z "$list" ]]; then
    echo '  Sin cuentas.'
    adm_wait_enter; return
  fi
  while IFS= read -r u; do
    if [[ -z "$u" ]]; then continue; fi
    count=$((count + 1))
    exp="$(chage -l "$u" 2>/dev/null | sed -n 's/^Account expires *: //p' | head -n 1)" || exp=""
    if [[ -z "$exp" ]]; then exp="N/D"; fi
    printf '  %-20s expira: %s\n' "$u" "$exp"
  done <<<"$list"
  printf '\n  Total: %s\n' "$count"
  adm_wait_enter
}

adm_delete_ssh_account() {
  if adm_preview_guard; then adm_wait_enter; return; fi
  local user="" confirm=""
  clear || true
  printf '\n  ELIMINAR CUENTA SSH\n  =====================\n'
  adm_list_ssh_accounts all >/dev/null 2>&1 || true
  read -r -p 'Usuario a eliminar: ' user || user=""
  if ! adm_valid_username "$user" || [[ "$user" == "root" ]]; then
    echo 'Usuario no válido.'
    adm_wait_enter; return
  fi
  if ! id "$user" >/dev/null 2>&1; then
    echo "La cuenta ${user} no existe."
    adm_wait_enter; return
  fi
  read -r -p "Escribe el usuario (${user}) para confirmar: " confirm || confirm=""
  if [[ "$confirm" != "$user" ]]; then
    echo 'Operación cancelada.'
    adm_wait_enter; return
  fi
  if userdel -r "$user" 2>/dev/null; then
    echo "Cuenta ${user} eliminada."
  else
    echo "No se pudo eliminar ${user} (¿cuenta en uso o sin userdel?)."
  fi
  adm_wait_enter
}

adm_reset_ssh_password() {
  if adm_preview_guard; then adm_wait_enter; return; fi
  local user="" pass=""
  clear || true
  printf '\n  CAMBIAR CONTRASEÑA SSH DE CUENTA\n  ==================================\n'
  read -r -p 'Usuario: ' user || user=""
  if ! adm_valid_username "$user" || ! id "$user" >/dev/null 2>&1; then
    echo 'Usuario no válido o inexistente.'
    adm_wait_enter; return
  fi
  pass="$(adm_generate_password)"
  if printf '%s:%s\n' "$user" "$pass" | chpasswd; then
    printf '\n  Usuario:    %s\n  Contraseña: %s\n' "$user" "$pass"
  else
    echo 'No se pudo aplicar la contraseña.'
  fi
  adm_wait_enter
}

adm_ssh_menu() {
  local c=""
  while true; do
    clear || true
    printf '\n  SSH [%s]\n  ==========\n' "$(sd_t menu_word)"
    printf '  Cuentas SSH reales: %s\n\n' "$(adm_count_ssh_accounts)"
    printf '  1) Listar cuentas SSH\n'
    printf '  2) Crear cuenta SSH\n'
    printf '  3) Crear cuenta SSH de prueba\n'
    printf '  4) Cambiar contraseña de una cuenta\n'
    printf '  5) Eliminar cuenta SSH\n'
    printf '  6) Estado del servicio SSH\n'
    printf '  7) Cambiar claves del host SSH\n'
    printf '  0) Volver al menú principal\n'
    if ! read -r -p 'Selecciona una opción: ' c; then break; fi
    case "$c" in
      1) adm_list_ssh_accounts all ;;
      2) adm_create_ssh_account normal ;;
      3) adm_create_ssh_account trial ;;
      4) adm_reset_ssh_password ;;
      5) adm_delete_ssh_account ;;
      6) (systemctl --no-pager status ssh.service 2>/dev/null || systemctl --no-pager status sshd.service 2>/dev/null || echo 'Servicio SSH no encontrado.') || true; adm_wait_enter ;;
      7) adm_change_ssh_key ;;
      0|q|Q) break ;;
      *) echo 'Opción no válida.'; sleep 1 ;;
    esac
  done
}

adm_trial_menu() {
  local c=""
  while true; do
    clear || true
    printf '\n  %s [%s]\n  =============\n' "$(sd_t test_label)" "$(sd_t menu_word)"
    printf '  Cuentas SSH de prueba: ver opción 2\n\n'
    printf '  1) Crear cuenta SSH de prueba (1 día por defecto)\n'
    printf '  2) Listar cuentas SSH de prueba\n'
    printf '  3) Cambiar contraseña de una cuenta de prueba\n'
    printf '  4) Eliminar una cuenta de prueba\n'
    printf '  0) Volver al menú principal\n'
    if ! read -r -p 'Selecciona una opción: ' c; then break; fi
    case "$c" in
      1) adm_create_ssh_account trial ;;
      2) adm_list_ssh_accounts trial ;;
      3) adm_reset_ssh_password ;;
      4) adm_delete_ssh_account ;;
      0|q|Q) break ;;
      *) echo 'Opción no válida.'; sleep 1 ;;
    esac
  done
}

adm_protocol_menu() { # $1=vmess|vless|trojan
  local proto="${1:-vless}" upper="" c="" name="" cred="" port="" st=""
  upper="$(printf '%s' "$proto" | tr '[:lower:]' '[:upper:]')"
  while true; do
    clear || true
    printf '\n  %s [%s]\n  ==========\n' "$upper" "$(sd_t menu_word)"
    printf '  Clientes %s reales: %s\n\n' "$upper" "$(adm_count_protocol "$proto")"
    printf '  1) Estado del servicio\n'
    printf '  2) Listar clientes\n'
    printf '  3) Añadir cliente\n'
    printf '  4) Eliminar cliente\n'
    printf '  5) Reiniciar motor\n'
    printf '  0) Volver al menú principal\n'
    if ! read -r -p 'Selecciona una opción: ' c; then break; fi
    case "$c" in
      1)
        case "$proto" in
          trojan) st="$(adm_trojan_state)"; printf '  Estado TROJAN: %s\n' "$(adm_estado_es "$st")"; (systemctl --no-pager status trojan-go.service 2>/dev/null || systemctl --no-pager status trojan.service 2>/dev/null || systemctl --no-pager status socksdeck-xray.service 2>/dev/null || echo 'Motor TROJAN no encontrado.') || true ;;
          *) st="$(adm_service_state socksdeck-xray.service xray.service)"; printf '  Estado XRAY (%s): %s\n' "$upper" "$(adm_estado_es "$st")"; (systemctl --no-pager status socksdeck-xray.service 2>/dev/null || systemctl --no-pager status xray.service 2>/dev/null || echo 'Servicio Xray no encontrado.') || true ;;
        esac
        adm_wait_enter
        ;;
      2)
        clear || true
        printf '\n  CLIENTES %s\n  ===========\n' "$upper"
        if ! adm_proto_py list "$proto"; then
          echo 'python3/python no disponible; extracto directo de las configs:'
          grep -hE '"email"|"id"|"name"|"password"|"uuid"' /etc/socksdeck-xray/config.json /etc/xray/config.json /etc/socksdeck-sing-box/config.json /etc/sing-box/config.json /etc/trojan-go/config.json 2>/dev/null || true
        fi
        adm_wait_enter
        ;;
      3)
        if adm_preview_guard; then adm_wait_enter; continue; fi
        clear || true
        printf '\n  AÑADIR CLIENTE %s\n  =================\n' "$upper"
        read -r -p 'Nombre/email del cliente: ' name || name=""
        if ! adm_valid_client_name "$name"; then
          echo 'Nombre no válido (empieza alfanumérico; a-z A-Z 0-9 _ . -, 3-112 caracteres).'
          adm_wait_enter; continue
        fi
        if [[ "$proto" == "trojan" ]]; then
          cred="$(adm_generate_password)"
        else
          cred="$(adm_generate_uuid)"
          if [[ -z "$cred" ]]; then echo 'No se pudo generar UUID.'; adm_wait_enter; continue; fi
        fi
        read -r -p 'Puerto si hay que crear el motor (Enter=10000): ' port || port=""
        if ! [[ "$port" =~ ^[0-9]+$ ]] || (( port < 1 || port > 65535 )); then port="10000"; fi
        printf 'Aplicando cliente %s en %s (credencial: %s)...\n' "$name" "$upper" "$cred"
        if ( export ADM_ACTION=add ADM_NAME="$name" ADM_CRED="$cred" ADM_PORT="$port"; adm_proto_py apply "$proto" ); then
          printf 'Cliente creado. Guarda la credencial: %s\n' "$cred"
        else
          echo 'No se pudo aplicar: revisa que el motor Xray/Trojan-Go exista (opción 5 o Actualizar script) y que haya config de protocolo.'
        fi
        adm_wait_enter
        ;;
      4)
        if adm_preview_guard; then adm_wait_enter; continue; fi
        clear || true
        printf '\n  ELIMINAR CLIENTE %s\n  ===================\n' "$upper"
        read -r -p 'Nombre/email (o contraseña si es Trojan-Go) a eliminar: ' name || name=""
        if [[ -z "$name" ]]; then echo 'Operación cancelada.'; adm_wait_enter; continue; fi
        if ( export ADM_ACTION=del ADM_NAME="$name" ADM_CRED="" ADM_PORT="10000"; adm_proto_py apply "$proto" ); then
          printf 'Cliente %s eliminado de %s.\n' "$name" "$upper"
        else
          echo 'No se encontró el cliente o no se pudo aplicar.'
        fi
        adm_wait_enter
        ;;
      5)
        if adm_preview_guard; then adm_wait_enter; continue; fi
        case "$proto" in
          trojan) (systemctl restart trojan-go.service 2>/dev/null || systemctl restart trojan.service 2>/dev/null || systemctl restart socksdeck-xray.service 2>/dev/null || systemctl restart xray.service 2>/dev/null || echo 'Motor no encontrado.') || true ;;
          *) (systemctl restart socksdeck-xray.service 2>/dev/null || systemctl restart xray.service 2>/dev/null || echo 'Servicio Xray no encontrado.') || true ;;
        esac
        adm_wait_enter
        ;;
      0|q|Q) break ;;
      *) echo 'Opción no válida.'; sleep 1 ;;
    esac
  done
}

# ── Agregar dominio: DOMAIN / CLOUDFLARE / NS funcionales ────────────────
adm_add_host() {
  if adm_preview_guard; then adm_wait_enter; return; fi
  local cur_domain="" cur_cf="" cur_ns="" new_domain="" new_cf="" new_ns=""
  local old_esc="" ts="" f="" i=0 valid=1
  local -a bak_files=() bak_paths=()
  clear || true
  printf '\n  %s [%s]\n  ===============\n' "$(sd_t add_domain_label)" "$(sd_t menu_word)"
  cur_domain="$(adm_domain_value)"; cur_cf="$(adm_cloudflare_domain "$cur_domain")"; cur_ns="$(adm_ns_domain "$cur_domain")"
  printf '  Dominio:    %s\n  CLOUDFLARE: %s\n  NS:         %s\n\n' "$cur_domain" "$cur_cf" "$cur_ns"
  printf '  Enter sin escribir conserva el valor mostrado.\n'
  if ! read -r -p 'Dominio (ej. ws-tunel.ejemplo.com): ' new_domain; then adm_wait_enter; return; fi
  if [[ -z "$new_domain" ]]; then new_domain="$cur_domain"; fi
  new_domain="$(printf '%s' "$new_domain" | tr '[:upper:]' '[:lower:]')"
  if [[ "$new_domain" == "N/D" ]] || ! adm_valid_dns_name "$new_domain"; then
    echo 'Dominio no válido: escribe un nombre DNS completo (ej. ws-tunel.ejemplo.com).'
    adm_wait_enter; return
  fi
  if ! read -r -p "CLOUDFLARE (Enter=${cur_cf}): " new_cf; then adm_wait_enter; return; fi
  if [[ -z "$new_cf" ]]; then new_cf="$(adm_cloudflare_domain "$new_domain")"; fi
  new_cf="$(printf '%s' "$new_cf" | tr '[:upper:]' '[:lower:]')"
  if ! adm_valid_dns_name "$new_cf"; then echo 'CLOUDFLARE no válido.'; adm_wait_enter; return; fi
  if ! read -r -p "NS (Enter=${cur_ns}): " new_ns; then adm_wait_enter; return; fi
  if [[ -z "$new_ns" ]]; then new_ns="$(adm_ns_domain "$new_domain")"; fi
  new_ns="$(printf '%s' "$new_ns" | tr '[:upper:]' '[:lower:]')"
  if ! adm_valid_dns_name "$new_ns"; then echo 'NS no válido.'; adm_wait_enter; return; fi
  if ! install -d -m 0755 /etc/socksdeck; then echo 'No se pudo crear /etc/socksdeck.'; adm_wait_enter; return; fi
  ts="$(date +%Y%m%d%H%M%S 2>/dev/null || printf '%s' "$$")"
  for f in /etc/caddy/socksdeck.Caddyfile /etc/socksdeck/control-plane.env; do
    if [[ -r "$f" ]] && cp -a "$f" "$f.bak-${ts}"; then
      bak_files+=("$f"); bak_paths+=("$f.bak-${ts}")
    fi
  done
  if [[ "$cur_domain" != "N/D" && "$cur_domain" != "$new_domain" ]]; then
    old_esc="$(printf '%s' "$cur_domain" | sed 's/\./\\./g')"
    for f in /etc/caddy/socksdeck.Caddyfile /etc/socksdeck/control-plane.env; do
      if [[ -r "$f" ]] && grep -Fq "$cur_domain" "$f"; then
        sed -i "s|${old_esc}|${new_domain}|g" "$f" || true
      fi
    done
  fi
  if command -v caddy >/dev/null 2>&1 && [[ -r /etc/caddy/Caddyfile ]]; then
    if ! caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile >/dev/null 2>&1; then
      valid=0
      for ((i = 0; i < ${#bak_files[@]}; i++)); do cp -a "${bak_paths[i]}" "${bak_files[i]}" || true; done
      echo 'Caddy no validó la configuración: se restauraron los ficheros anteriores.'
      adm_wait_enter; return
    fi
    systemctl reload caddy >/dev/null 2>&1 || systemctl restart caddy >/dev/null 2>&1 || true
  fi
  printf '%s\n' "$new_domain" > /etc/socksdeck/domain || true
  printf '%s\n' "$new_cf" > /etc/socksdeck/cloudflare-domain || true
  printf '%s\n' "$new_ns" > /etc/socksdeck/ns-domain || true
  chmod 0644 /etc/socksdeck/domain /etc/socksdeck/cloudflare-domain /etc/socksdeck/ns-domain 2>/dev/null || true
  printf '\n  Dominio aplicado\n  Dominio:    %s\n  CLOUDFLARE: %s\n  NS:         %s\n' "$new_domain" "$new_cf" "$new_ns"
  printf '  El DNS público debe apuntar a la IP de esta VPS para que Caddy emita el certificado.\n'
  adm_wait_enter
}

adm_schedule_reboot_menu() {
  if adm_preview_guard; then adm_wait_enter; return; fi
  local c="" ans=""
  while true; do
    clear || true
    printf '\n  REBOOT PROGRAMADO\n  =================\n'
    printf '  Actual: %s\n\n' "$(adm_reboot_display)"
    printf '  1) Programar reinicio diario 02:00\n'
    printf '  2) Eliminar reinicio programado de SocksDeck\n'
    printf '  0) Volver\n'
    if ! read -r -p 'Selecciona una opción: ' c; then break; fi
    case "$c" in
      1)
        read -r -p '¿Programar reboot diario a las 02:00? (s/N): ' ans || ans=""
        if [[ "$ans" =~ ^[Ss]$ ]]; then
          install -d -m 0755 /etc/cron.d || true
          printf '0 2 * * * root /sbin/reboot\n' > /etc/cron.d/socksdeck-reboot || true
          chmod 0644 /etc/cron.d/socksdeck-reboot 2>/dev/null || true
          systemctl restart cron >/dev/null 2>&1 || systemctl restart cronie >/dev/null 2>&1 || true
          echo 'Reinicio diario programado a las 02:00.'
        else echo 'Operación cancelada.'; fi
        adm_wait_enter ;;
      2)
        read -r -p '¿Eliminar /etc/cron.d/socksdeck-reboot? (s/N): ' ans || ans=""
        if [[ "$ans" =~ ^[Ss]$ ]]; then rm -f /etc/cron.d/socksdeck-reboot; echo 'Eliminado.'; else echo 'Operación cancelada.'; fi
        adm_wait_enter ;;
      0|q|Q) break ;;
      *) echo 'Opción no válida.'; sleep 1 ;;
    esac
  done
}

adm_license_settings() {
  local c="" v="" masked=""
  while true; do
    clear || true
    printf '\n  LICENCIA\n  ========\n'
    printf '  Plan:     %s\n' "$(adm_estado_field plan)"
    printf '  Expira:   %s (Expira en: %s)\n' "$(adm_license_expires_raw)" "$(adm_expiry_in)"
    printf '  Usuario:  %s\n' "$(adm_license_user)"
    printf '  API:      %s\n\n' "$(adm_estado_field api)"
    printf '  1) Registrar/actualizar usuario de licencia\n'
    printf '  2) Registrar/actualizar expiración (YYYY-MM-DD o sin)\n'
    printf '  3) Ver /root/.adm/estado.json (clave oculta)\n'
    printf '  4) Actualizar expiración desde la oficina de licencias\n'
    printf '  0) Volver\n'
    if ! read -r -p 'Selecciona una opción: ' c; then break; fi
    case "$c" in
      1)
        if adm_preview_guard; then adm_wait_enter; continue; fi
        read -r -p 'Usuario de licencia: ' v || v=""
        if [[ "$v" =~ ^[A-Za-z0-9@._-]{1,80}$ ]]; then
          install -d -m 0755 /etc/socksdeck || true
          printf '%s\n' "$v" > /etc/socksdeck/license-user || true
          chmod 0644 /etc/socksdeck/license-user 2>/dev/null || true
          echo 'Usuario guardado en /etc/socksdeck/license-user.'
        else echo 'Usuario no válido.'; fi
        adm_wait_enter ;;
      2)
        if adm_preview_guard; then adm_wait_enter; continue; fi
        read -r -p 'Expiración YYYY-MM-DD (o sin = Sin caducidad): ' v || v=""
        install -d -m 0755 /etc/socksdeck || true
        if [[ "$v" == "sin" || "$v" == "Sin" || "$v" == "SIN" ]]; then
          printf 'Sin caducidad\n' > /etc/socksdeck/license-expiry || true
          echo 'Expiración registrada: Sin caducidad.'
        elif [[ "$v" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] && date -d "$v" +%F >/dev/null 2>&1; then
          printf '%s\n' "$v" > /etc/socksdeck/license-expiry || true
          echo "Expiración registrada: ${v} (Expira en: $(adm_expiry_in))."
        else echo 'Fecha no válida.'; fi
        chmod 0644 /etc/socksdeck/license-expiry 2>/dev/null || true
        adm_wait_enter ;;
      3)
        if [[ -r /root/.adm/estado.json ]]; then
          masked="$(sed 's/"key":"[^"]*"/"key":"****"/g' /root/.adm/estado.json 2>/dev/null)"
          printf '%s\n' "$masked"
        else echo '/root/.adm/estado.json no encontrado.'; fi
        adm_wait_enter ;;
      4) if adm_preview_guard; then adm_wait_enter; else adm_license_refresh; fi ;;
      0|q|Q) break ;;
      *) echo 'Opción no válida.'; sleep 1 ;;
    esac
  done
}

adm_public_ip() {
  local -a hits=()
  local u="" best="" bc=0 c=0 j=0 i=0
  for u in https://api.ipify.org https://ifconfig.me https://icanhazip.com; do
    hits+=("$(curl -4 -fsS --max-time 8 "$u" 2>/dev/null | tr -d '[:space:]' || true)")
  done
  for i in "${!hits[@]}"; do
    if [[ -z "${hits[i]}" ]]; then continue; fi
    c=0
    for j in "${!hits[@]}"; do
      if [[ "${hits[i]}" == "${hits[j]}" ]]; then c=$((c + 1)); fi
    done
    if (( c > bc )); then bc=$c; best="${hits[i]}"; fi
  done
  if [[ -z "$best" ]]; then return 1; fi
  printf '%s' "$best"
}

adm_license_refresh() {
  local key="" api="" ip="" ts="" nonce="" sig="" out="" pybin="" merged=0 exp_raw=""
  clear || true
  printf '\n  ACTUALIZAR EXPIRACIÓN DE LICENCIA\n  =================================\n'
  key="$(adm_first_line_file /root/.adm/key)"
  if [[ -z "$key" ]]; then
    echo 'No hay clave en /root/.adm/key; activa la licencia con el instalador.'
    adm_wait_enter; return
  fi
  if ! command -v curl >/dev/null 2>&1 || ! command -v openssl >/dev/null 2>&1; then
    echo 'Faltan curl u openssl.'
    adm_wait_enter; return
  fi
  api="$(adm_estado_field api)"
  if [[ -z "$api" ]]; then api="https://api.socksdeck-jdlc.online/v1"; fi
  api="${api%/}"
  ip="$(adm_public_ip)" || ip=""
  if [[ -z "$ip" ]]; then
    echo 'No se pudo detectar la IP pública (la oficina exige la IP real).'
    adm_wait_enter; return
  fi
  ts="$(date +%s)"
  nonce="$(od -An -tx1 -N16 /dev/urandom 2>/dev/null | tr -d ' \n')" || nonce=""
  if [[ -z "$nonce" ]]; then echo 'No se pudo generar nonce.'; adm_wait_enter; return; fi
  sig="$(printf 'v1|%s|%s|%s|%s' "activate" "$ip" "$ts" "$nonce" | openssl dgst -sha256 -hmac "$key" 2>/dev/null | awk '{print $NF}')" || sig=""
  if [[ -z "$sig" ]]; then echo 'No se pudo firmar la petición (openssl).'; adm_wait_enter; return; fi
  out="$(mktemp /tmp/socksdeck-license-XXXXXX 2>/dev/null)" || out=""
  if [[ -z "$out" ]]; then echo 'mktemp no disponible.'; adm_wait_enter; return; fi
  printf 'Consultando %s/activate (IP %s)...\n' "$api" "$ip"
  if ! curl -4 -fsS --max-time 30 -o "$out" \
      --data-urlencode "key=${key}" --data-urlencode "ip=${ip}" \
      --data-urlencode "ts=${ts}" --data-urlencode "nonce=${nonce}" \
      --data-urlencode "sig=${sig}" "${api}/activate"; then
    echo 'La oficina de licencias no respondió.'
    rm -f "$out"
    adm_wait_enter; return
  fi
  if ! grep -Eq '"ok"[[:space:]]*:[[:space:]]*true' "$out"; then
    echo 'La oficina rechazó la petición:'
    cat "$out" 2>/dev/null || true
    printf '\n'
    rm -f "$out"
    adm_wait_enter; return
  fi
  pybin=""
  if command -v python3 >/dev/null 2>&1 && python3 -c 'pass' >/dev/null 2>&1; then pybin="python3";
  elif command -v python >/dev/null 2>&1 && python -c 'pass' >/dev/null 2>&1; then pybin="python"; fi
  if [[ -n "$pybin" ]]; then
    if "$pybin" - "$out" "$ip" <<'PY'
import json, os, sys
resp = json.load(open(sys.argv[1], encoding="utf-8"))
p = "/root/.adm/estado.json"
try:
    d = json.load(open(p, encoding="utf-8"))
except Exception:
    d = {}
if not isinstance(d, dict):
    d = {}
if isinstance(resp, dict):
    if resp.get("plan") is not None:
        d["plan"] = resp.get("plan")
    if "expires" in resp:
        d["expires"] = resp.get("expires")
d["ip"] = sys.argv[2]
os.makedirs(os.path.dirname(p), exist_ok=True)
tmp = p + ".tmp-adm"
with open(tmp, "w", encoding="utf-8") as fh:
    fh.write(json.dumps(d) + "\n")
os.chmod(tmp, 0o600)
os.replace(tmp, p)
PY
    then
      merged=1
    fi
  fi
  if (( merged == 0 )); then
    if grep -qsE '"expires"[[:space:]]*:[[:space:]]*null' "$out"; then
      exp_raw="$(sd_t no_expiry)"
    else
      exp_raw="$(sed -n 's/.*"expires"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$out" 2>/dev/null | head -n 1)"
    fi
    if [[ -n "$exp_raw" ]]; then
      install -d -m 0755 /etc/socksdeck || true
      printf '%s\n' "$exp_raw" > /etc/socksdeck/license-expiry || true
      chmod 0644 /etc/socksdeck/license-expiry 2>/dev/null || true
      echo 'Expiración guardada en /etc/socksdeck/license-expiry.'
    fi
  fi
  rm -f "$out"
  printf 'Licencia actualizada. Plan: %s | Expira en: %s\n' "$(adm_estado_field plan)" "$(adm_expiry_in)"
  adm_wait_enter
}

adm_ssh_auto_menu_settings() {
  local c="" state=""
  if [[ ! -x /usr/local/sbin/socksdeck-ssh-menu ]]; then
    printf '\n  El control del menú SSH automático no está instalado.\n'
    adm_wait_enter
    return 0
  fi
  while true; do
    state="$(/usr/local/sbin/socksdeck-ssh-menu status 2>/dev/null || printf 'unknown')"
    clear || true
    printf '\n  %s\n  ==============================\n' "$(sd_t ssh_auto_menu)"
    if [[ "$state" == "enabled" ]]; then
      printf '  %s\n' "$(sd_t ssh_auto_enabled)"
    else
      printf '  %s\n' "$(sd_t ssh_auto_disabled)"
    fi
    printf '\n  1) %s\n' "$(sd_t ssh_auto_enable)"
    printf '  2) %s\n' "$(sd_t ssh_auto_disable)"
    printf '  0) %s\n' "$(sd_t back_label)"
    if ! read -r -p 'Selecciona una opción: ' c; then break; fi
    case "$c" in
      1) /usr/local/sbin/socksdeck-ssh-menu enable; adm_wait_enter ;;
      2) /usr/local/sbin/socksdeck-ssh-menu disable; adm_wait_enter ;;
      0|q|Q) break ;;
      *) echo 'Opción no válida.'; sleep 1 ;;
    esac
  done
}

adm_seting_menu() {
  local c=""
  while true; do
    clear || true
    printf '\n  %s [%s]\n  =============\n' "$(sd_t settings_label)" "$(sd_t menu_word)"
    printf '  1) Agregar dominio (Dominio / CLOUDFLARE / NS)\n'
    printf '  2) Optimizar VPS\n'
    printf '  3) Actualizar sistema operativo\n'
    printf '  4) Paquetes y herramientas\n'
    printf '  5) Formatear VPS / cambiar de SO\n'
    printf '  6) Reinicio programado\n'
    printf '  7) Licencia: User y expiración\n'
    printf '  8) Tema del menú\n'
    printf '  9) %s\n' "$(sd_t ssh_auto_menu)"
    printf '  0) Volver al menú principal\n'
    if ! read -r -p 'Selecciona una opción: ' c; then break; fi
    case "$c" in
      1) adm_add_host ;;
      2) adm_optimize_vps ;;
      3) adm_update_os ;;
      4) adm_install_packages ;;
      5) adm_format_vps ;;
      6) adm_schedule_reboot_menu ;;
      7) adm_license_settings ;;
      8) adm_menu_theme_menu ;;
      9) adm_ssh_auto_menu_settings ;;
      0|q|Q) break ;;
      *) echo 'Opción no válida.'; sleep 1 ;;
    esac
  done
}

# ── En ejecución: servicios en ejecución ───────────────────────────────
ADM_RUN_LABELS=("SOCKSDECK-API" "CADDY" "NGINX" "SSH" "XRAY" "SING-BOX" "SOCKS5-3PROXY" "STUNNEL" "DROPBEAR" "POSTGRESQL" "TROJAN-GO")
ADM_RUN_UNITS=("socksdeck-api.service" "caddy.service" "nginx.service" "ssh.service" "socksdeck-xray.service" "socksdeck-sing-box.service" "socksdeck-3proxy.service" "stunnel4.service" "dropbear.service" "postgresql.service" "trojan-go.service")
ADM_PICK_INDEX=-1

adm_running_state() { # $1=etiqueta $2=unidad (muestra Activo/Inactivo/—)
  local st=""
  if [[ "$1" == "SSH" ]]; then st="$(adm_service_state ssh.service sshd.service)"; else st="$(adm_service_state "$2")"; fi
  adm_estado_es "$st"
}

adm_running_pick() {
  local i=0 choice=""
  for ((i = 0; i < ${#ADM_RUN_LABELS[@]}; i++)); do
    printf '  %2d) %-16s %s\n' "$((i + 1))" "${ADM_RUN_LABELS[i]}" "$(adm_running_state "${ADM_RUN_LABELS[i]}" "${ADM_RUN_UNITS[i]}")"
  done
  read -r -p 'Número de servicio: ' choice || choice=""
  if ! [[ "$choice" =~ ^[0-9]+$ ]] || (( choice < 1 || choice > ${#ADM_RUN_LABELS[@]} )); then
    echo 'Selección no válida.'
    return 1
  fi
  ADM_PICK_INDEX=$((choice - 1))
}

adm_running_restart_one() {
  local idx="$1" label="${ADM_RUN_LABELS[$1]}" unit="${ADM_RUN_UNITS[$1]}"
  if [[ "$label" == "SSH" ]]; then
    if systemctl restart ssh.service 2>/dev/null || systemctl restart sshd.service 2>/dev/null; then
      echo 'SSH reiniciado.'
    else echo 'No se pudo reiniciar SSH.'; fi
    return
  fi
  if systemctl restart "$unit" 2>/dev/null; then
    echo "${label} reiniciado."
  else
    echo "No se pudo reiniciar ${label} (${unit})."
  fi
}

adm_running_menu() {
  local c="" i=0
  while true; do
    clear || true
    printf '\n  %s [%s]\n  ==============\n' "$(sd_t running_label)" "$(sd_t menu_word)"
    for ((i = 0; i < ${#ADM_RUN_LABELS[@]}; i++)); do
      printf '  %-16s %s\n' "${ADM_RUN_LABELS[i]}" "$(adm_running_state "${ADM_RUN_LABELS[i]}" "${ADM_RUN_UNITS[i]}")"
    done
    printf '\n  1) Ver logs de un servicio\n'
    printf '  2) Reiniciar un servicio\n'
    printf '  3) Reiniciar ADM (socksdeck-api)\n'
    printf '  4) Ver logs del ADM\n'
    printf '  0) Volver al menú principal\n'
    if ! read -r -p 'Selecciona una opción: ' c; then break; fi
    case "$c" in
      1)
        if adm_running_pick; then
          if [[ "${ADM_RUN_LABELS[ADM_PICK_INDEX]}" == "SSH" ]]; then
            (journalctl -u ssh.service -n 100 --no-pager 2>/dev/null || journalctl -u sshd.service -n 100 --no-pager 2>/dev/null || echo 'Sin logs de SSH.') || true
          else
            journalctl -u "${ADM_RUN_UNITS[ADM_PICK_INDEX]}" -n 100 --no-pager || true
          fi
        fi
        adm_wait_enter ;;
      2)
        if adm_preview_guard; then adm_wait_enter; continue; fi
        if adm_running_pick; then adm_running_restart_one "$ADM_PICK_INDEX"; fi
        adm_wait_enter ;;
      3) if adm_preview_guard; then adm_wait_enter; else systemctl restart socksdeck-api.service && echo 'ADM reiniciado.' || true; adm_wait_enter; fi ;;
      4) journalctl -u socksdeck-api.service -n 100 --no-pager || true; adm_wait_enter ;;
      0|q|Q) break ;;
      *) echo 'Opción no válida.'; sleep 1 ;;
    esac
  done
}

# ── RESPALDO ────────────────────────────────────────────────────────
adm_backup_list_files() {
  local f=""
  for f in /var/backups/socksdeck/socksdeck-backup-*.tar.gz; do
    if [[ -r "$f" ]]; then printf '%s\n' "$f"; fi
  done
}

adm_backup_create() {
  if adm_preview_guard; then adm_wait_enter; return; fi
  local dir="/var/backups/socksdeck" ts="" out="" manifest="" base=""
  local -a paths=()
  local p=""
  clear || true
  printf '\n  CREAR RESPALDO\n  =============\n'
  install -d -o root -g root -m 0700 "$dir" || true
  for p in /etc/socksdeck /etc/socksdeck-xray /etc/socksdeck-sing-box /etc/socksdeck-proxy \
           /etc/xray /etc/sing-box /etc/trojan-go /etc/caddy \
           /usr/local/share/socksdeck-autoscript /root/.adm; do
    if [[ -e "$p" ]]; then paths+=("$p"); fi
  done
  if (( ${#paths[@]} == 0 )); then
    echo 'No hay rutas SocksDeck que respaldar todavía.'
    adm_wait_enter; return
  fi
  ts="$(date +%Y%m%d-%H%M%S 2>/dev/null || printf '%s' "$$")"
  out="${dir}/socksdeck-backup-${ts}.tar.gz"
  manifest="$(mktemp /tmp/socksdeck-manifest-XXXXXX)" || manifest=""
  if [[ -n "$manifest" ]]; then
    {
      printf 'Respaldo SocksDeck %s\n' "$ts"
      printf 'Host: %s\n' "$(hostname 2>/dev/null || printf '?')"
      printf 'Domain: %s\n' "$(adm_domain_value)"
      date -u +'%FT%TZ'
    } > "$manifest" || true
    base="$(basename "$manifest")"
    if tar -czf "$out" --ignore-failed-read "${paths[@]}" -C "$(dirname "$manifest")" "$base" 2>/dev/null; then
      if tar -tzf "$out" >/dev/null 2>&1; then
        printf 'Respaldo creado y verificado:\n  %s\n' "$out"
        ls -lh "$out" 2>/dev/null || true
      else
        echo 'El respaldo se creó pero no supera la verificación (tar -tzf).'
      fi
    else
      echo 'tar falló al crear el respaldo.'
      rm -f "$out"
    fi
    rm -f "$manifest"
  else
    echo 'mktemp no disponible.'
  fi
  adm_wait_enter
}

adm_backup_pick() { # imprime lista; ADM_RESPALDO_FILE= ruta elegida o vacío
  local f="" n=0 choice="" listed=""
  ADM_RESPALDO_FILE=""
  listed="$(adm_backup_list_files)"
  if [[ -z "$listed" ]]; then echo 'No hay respaldos en /var/backups/socksdeck.'; return 1; fi
  while IFS= read -r f; do
    if [[ -z "$f" ]]; then continue; fi
    n=$((n + 1))
    printf '  %2d) %s\n' "$n" "$f"
  done <<<"$listed"
  read -r -p 'Número de respaldo: ' choice || choice=""
  if ! [[ "$choice" =~ ^[0-9]+$ ]] || (( choice < 1 || choice > n )); then
    echo 'Selección no válida.'
    return 1
  fi
  ADM_RESPALDO_FILE="$(printf '%s\n' "$listed" | sed -n "${choice}p")"
  [[ -n "$ADM_RESPALDO_FILE" && -r "$ADM_RESPALDO_FILE" ]]
}
ADM_RESPALDO_FILE=""

adm_backup_menu() {
  local c="" ans="" unit=""
  while true; do
    clear || true
    printf '\n  %s [%s]\n  =============\n' "$(sd_t backup_label)" "$(sd_t menu_word)"
    printf '  1) Crear respaldo\n'
    printf '  2) Listar respaldos\n'
    printf '  3) Verificar respaldo (tar -tzf)\n'
    printf '  4) Restaurar respaldo\n'
    printf '  5) Eliminar respaldo\n'
    printf '  0) Volver al menú principal\n'
    if ! read -r -p 'Selecciona una opción: ' c; then break; fi
    case "$c" in
      1) adm_backup_create ;;
      2)
        clear || true
        printf '\n  RESPALDOS\n  =======\n'
        if adm_backup_list_files | grep -q .; then
          adm_backup_list_files | while IFS= read -r f; do ls -lh "$f" 2>/dev/null || printf '  %s\n' "$f"; done
        else echo 'No hay respaldos.'; fi
        adm_wait_enter ;;
      3)
        clear || true
        printf '\n  VERIFICAR RESPALDO\n  =================\n'
        if adm_backup_pick; then
          if tar -tzf "$ADM_RESPALDO_FILE" >/dev/null 2>&1; then echo "OK: ${ADM_RESPALDO_FILE}"; else echo "FALLO: ${ADM_RESPALDO_FILE} está corrupto."; fi
        fi
        adm_wait_enter ;;
      4)
        if adm_preview_guard; then adm_wait_enter; continue; fi
        clear || true
        printf '\n  RESTAURAR RESPALDO\n  =================\n'
        printf '  Esto sobrescribe la configuración de SocksDeck en / con el contenido del respaldo.\n'
        if adm_backup_pick; then
          if tar -tzf "$ADM_RESPALDO_FILE" >/dev/null 2>&1; then
            read -r -p 'Escribe RESTAURAR para confirmar: ' ans || ans=""
            if [[ "$ans" == "RESTAURAR" ]]; then
              if tar -xzf "$ADM_RESPALDO_FILE" -C / --preserve-permissions 2>/dev/null; then
                echo 'Respaldo restaurado. Reiniciando servicios…'
                for unit in socksdeck-api.service caddy.service socksdeck-xray.service socksdeck-sing-box.service socksdeck-3proxy.service; do
                  systemctl restart "$unit" >/dev/null 2>&1 || true
                done
              else echo 'La restauración falló.'; fi
            else echo 'Operación cancelada.'; fi
          else echo 'El respaldo no supera la verificación; no se restaura.'; fi
        fi
        adm_wait_enter ;;
      5)
        if adm_preview_guard; then adm_wait_enter; continue; fi
        clear || true
        printf '\n  ELIMINAR RESPALDO\n  ===============\n'
        if adm_backup_pick; then
          read -r -p "¿Eliminar ${ADM_RESPALDO_FILE}? (s/N): " ans || ans=""
          if [[ "$ans" =~ ^[Ss]$ ]]; then rm -f "$ADM_RESPALDO_FILE"; echo 'Eliminado.'; else echo 'Operación cancelada.'; fi
        fi
        adm_wait_enter ;;
      0|q|Q) break ;;
      *) echo 'Opción no válida.'; sleep 1 ;;
    esac
  done
}

# ── Puerto WS (OVPN) ────────────────────────────────────────────────
adm_ws_ports_show() {
  local cfg="" f=""
  clear || true
  printf '\n  %s [%s]\n  =====================\n' "$(sd_t ws_port_label)" "$(sd_t menu_word)"
  printf '\n== Puertos TCP en escucha ==\n'
  if command -v ss >/dev/null 2>&1; then ss -tlnp 2>/dev/null || true
  elif command -v netstat >/dev/null 2>&1; then netstat -tlnp 2>/dev/null || true
  else echo 'ss/netstat no disponible.'; fi
  printf '\n== Puertos UDP en escucha (OpenVPN) ==\n'
  if command -v ss >/dev/null 2>&1; then ss -ulnp 2>/dev/null || true
  elif command -v netstat >/dev/null 2>&1; then netstat -ulnp 2>/dev/null || true
  else echo 'ss/netstat no disponible.'; fi
  printf '\n== Motores por configuración ==\n'
  for cfg in /etc/socksdeck-xray/config.json /etc/xray/config.json /usr/local/etc/xray/config.json \
             /etc/socksdeck-sing-box/config.json /etc/sing-box/config.json /usr/local/etc/sing-box/config.json \
             /etc/trojan-go/config.json; do
    if [[ ! -r "$cfg" ]]; then continue; fi
    printf -- '-- %s\n' "$cfg"
    if command -v python3 >/dev/null 2>&1 && python3 -c 'pass' >/dev/null 2>&1; then
      python3 - "$cfg" <<'PY'
import json, sys
try:
    d = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception:
    print("  (JSON no legible)")
    raise SystemExit
for ib in d.get("inbounds") or []:
    if not isinstance(ib, dict):
        continue
    proto = ib.get("protocol") or ib.get("type") or "?"
    port = ib.get("port") or ib.get("listen_port") or "?"
    net = ((ib.get("streamSettings") or {}).get("network") or "-")
    print("  %s puerto=%s red=%s" % (proto, port, net))
if "local_port" in d:
    print("  trojan-go puerto=%s" % d.get("local_port"))
PY
    elif command -v python >/dev/null 2>&1; then
      python - "$cfg" <<'PY'
import json, sys
try:
    d = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception:
    print("  (JSON no legible)")
    raise SystemExit
for ib in d.get("inbounds") or []:
    if not isinstance(ib, dict):
        continue
    proto = ib.get("protocol") or ib.get("type") or "?"
    port = ib.get("port") or ib.get("listen_port") or "?"
    net = ((ib.get("streamSettings") or {}).get("network") or "-")
    print("  %s puerto=%s red=%s" % (proto, port, net))
if "local_port" in d:
    print("  trojan-go puerto=%s" % d.get("local_port"))
PY
    else
      grep -E '"port"|listen_port|local_port' "$cfg" 2>/dev/null || true
    fi
  done
  printf '\n== OpenVPN ==\n'
  for f in /etc/openvpn/*.conf /etc/openvpn/server/*.conf; do
    if [[ -r "$f" ]]; then
      printf -- '-- %s\n' "$f"
      grep -E '^[[:space:]]*(port|proto|dev)[[:space:]]+' "$f" 2>/dev/null || true
    fi
  done
  printf 'Servicio OpenVPN: %s\n' "$(adm_estado_es "$(adm_service_state openvpn.service openvpn@server.service)")"
  printf '\n== SSH-WS ==\n'
  printf 'Estado SSH-WS: %s\n' "$(adm_ssh_ws_state)"
  grep -RlE 'ssh-ws' /etc/socksdeck-xray /etc/xray /etc/socksdeck-sing-box /etc/sing-box /etc/caddy /etc/nginx 2>/dev/null || true
  printf '\n== Web (nginx/caddy) ==\n'
  for f in /etc/nginx/nginx.conf /etc/nginx/conf.d/*.conf /etc/caddy/Caddyfile /etc/caddy/socksdeck.Caddyfile; do
    if [[ -r "$f" ]]; then
      printf -- '-- %s\n' "$f"
      grep -E '^[[:space:]]*listen[[:space:]]+' "$f" 2>/dev/null || true
      awk 'NF && $1 !~ /^#/ {print "  sitio: " $1; exit}' "$f" 2>/dev/null || true
    fi
  done
}

adm_cfg_env_port() {
  local key="$1" def="$2" file="/etc/socksdeck/control-plane.env" line="" val=""
  if [[ -r "$file" ]]; then
    line="$(grep -m1 "^${key}=" "$file" 2>/dev/null || true)"
    val="${line#*=}"
    val="${val%\"}"; val="${val#\"}"; val="${val%\'}"; val="${val#\'}"
    if [[ "$val" =~ ^[0-9]+$ ]] && (( val >= 1024 && val <= 65535 )); then
      printf '%s' "$val"; return 0
    fi
  fi
  printf '%s' "$def"
}

adm_ws_port_menu() {
  local c="" p="" url="" code="" xray_port="" ss_port=""
  xray_port="$(adm_cfg_env_port SocksDeck__ProtocolEngines__XrayPort 8443)"
  ss_port="$(adm_cfg_env_port SocksDeck__ProtocolEngines__SingBoxPort 8388)"
  while true; do
    clear || true
    printf '\n  %s [%s]\n  =====================\n' "$(sd_t ws_port_label)" "$(sd_t menu_word)"
    printf '  Puertos WS/OVPN y estado SSH-WS (ver opción 1)\n\n'
    printf '  1) Ver puertos en escucha y configuración\n'
    printf '  2) Probar puertos locales 80/443/%s/%s\n' "$xray_port" "$ss_port"
    printf '  3) Estado nginx / caddy / xray / stunnel\n'
    printf '  0) Volver al menú principal\n'
    if ! read -r -p 'Selecciona una opción: ' c; then break; fi
    case "$c" in
      1) adm_ws_ports_show; adm_wait_enter ;;
      2)
        clear || true
        printf '\n  PRUEBA DE PUERTOS LOCALES\n  =========================\n'
        if command -v curl >/dev/null 2>&1; then
          for p in 80 443 "$xray_port" "$ss_port"; do
            if [[ "$p" == "80" ]]; then url="http://127.0.0.1:${p}/"; else url="https://127.0.0.1:${p}/"; fi
            code="$(curl -sk --connect-timeout 2 --max-time 4 -o /dev/null -w '%{http_code}' "$url" 2>/dev/null)" || code="sin respuesta"
            if [[ -z "$code" ]]; then code="sin respuesta"; fi
            printf '  puerto %s (%s): %s\n' "$p" "$url" "$code"
          done
        else echo 'curl no disponible.'; fi
        adm_wait_enter ;;
      3)
        (systemctl --no-pager status nginx.service 2>/dev/null || echo 'nginx: no encontrado') || true
        (systemctl --no-pager status caddy.service 2>/dev/null || echo 'caddy: no encontrado') || true
        (systemctl --no-pager status socksdeck-xray.service 2>/dev/null || systemctl --no-pager status xray.service 2>/dev/null || echo 'xray: no encontrado') || true
        (systemctl --no-pager status stunnel4.service 2>/dev/null || systemctl --no-pager status stunnel.service 2>/dev/null || echo 'stunnel: no encontrado') || true
        adm_wait_enter ;;
      0|q|Q) break ;;
      *) echo 'Opción no válida.'; sleep 1 ;;
    esac
  done
}

# ── Ancho de banda ────────────────────────────────────────────────────
adm_human_bytes() {
  local b="${1:-0}"
  if ! [[ "$b" =~ ^[0-9]+$ ]]; then printf 'N/D'; return; fi
  awk -v b="$b" 'BEGIN {u[1]="B"; u[2]="KiB"; u[3]="MiB"; u[4]="GiB"; u[5]="TiB"; v=b; i=1; while (v>=1024 && i<5) {v/=1024; i++} if (i==1) printf "%d %s", b, u[i]; else printf "%.2f %s", v, u[i]}'
}

adm_bandwidth_show() {
  local iface_path="" iface="" rx="" tx="" total_rx=0 total_tx=0 est=""
  clear || true
  printf '\n  %s [%s]\n  =====================\n' "$(sd_t bandwidth_label)" "$(sd_t menu_word)"
  printf '\n== Tráfico por interfaz (desde el arranque del sistema) ==\n'
  if [[ -d /sys/class/net ]]; then
    for iface_path in /sys/class/net/*; do
      if [[ ! -d "$iface_path/statistics" ]]; then continue; fi
      iface="$(basename "$iface_path")"
      rx="$(cat "$iface_path/statistics/rx_bytes" 2>/dev/null)" || rx=""
      tx="$(cat "$iface_path/statistics/tx_bytes" 2>/dev/null)" || tx=""
      if [[ "$rx" =~ ^[0-9]+$ ]]; then total_rx=$((total_rx + rx)); fi
      if [[ "$tx" =~ ^[0-9]+$ ]]; then total_tx=$((total_tx + tx)); fi
      printf '  %-14s RX %s  TX %s\n' "$iface" "$(adm_human_bytes "${rx:-0}")" "$(adm_human_bytes "${tx:-0}")"
    done
    printf '  %-14s RX %s  TX %s\n' "TOTAL" "$(adm_human_bytes "$total_rx")" "$(adm_human_bytes "$total_tx")"
    printf '  (la interfaz loopback está incluida en el TOTAL)\n'
  elif [[ -r /proc/net/dev ]]; then
    awk 'NR>2 {gsub(":","",$1); printf "  %-14s RX %s bytes  TX %s bytes\n", $1, $2, $10}' /proc/net/dev 2>/dev/null || true
  else
    echo 'Sin /sys/class/net ni /proc/net/dev.'
  fi
  if command -v ss >/dev/null 2>&1; then
    est="$(ss -tn state established 2>/dev/null | tail -n +2 | wc -l | tr -d ' ')" || est=""
    printf '\nConexiones TCP establecidas: %s\n' "${est:-N/D}"
  fi
}

adm_bandwith_menu() {
  local c="" ans=""
  while true; do
    clear || true
    printf '\n  %s [%s]\n  =====================\n' "$(sd_t bandwidth_label)" "$(sd_t menu_word)"
    printf '  1) Ver uso por interfaz\n'
    printf '  2) Resumen vnStat (instalar si falta)\n'
    printf '  3) Conexiones establecidas actuales\n'
    printf '  0) Volver al menú principal\n'
    if ! read -r -p 'Selecciona una opción: ' c; then break; fi
    case "$c" in
      1) adm_bandwidth_show; adm_wait_enter ;;
      2)
        clear || true
        printf '\n  VNSTAT\n  ======\n'
        if command -v vnstat >/dev/null 2>&1; then
          vnstat 2>/dev/null || vnstat -i eth0 2>/dev/null || echo 'vnStat sin datos todavía.'
        else
          read -r -p 'vnStat no instalado. ¿Instalarlo ahora? (s/N): ' ans || ans=""
          if [[ "$ans" =~ ^[Ss]$ ]]; then
            if adm_preview_guard; then adm_wait_enter; continue; fi
            apt-get update >/dev/null 2>&1 || true
            apt-get install -y vnstat || true
            systemctl enable --now vnstat >/dev/null 2>&1 || true
            vnstat 2>/dev/null || echo 'vnStat instalado; recopila datos con el tiempo.'
          else echo 'Operación cancelada.'; fi
        fi
        adm_wait_enter ;;
      3)
        clear || true
        printf '\n  CONEXIONES ESTABLECIDAS\n  =======================\n'
        if command -v ss >/dev/null 2>&1; then ss -tunp state established 2>/dev/null || true; else echo 'ss no disponible.'; fi
        adm_wait_enter ;;
      0|q|Q) break ;;
      *) echo 'Opción no válida.'; sleep 1 ;;
    esac
  done
}

# ── Tema del menú ────────────────────────────────────────────────────
adm_menu_theme_menu() {
  local c="" theme="" current=""
  while true; do
    ADM_BOX_W="$(adm_box_width)"; ADM_BOX_INNER=$((ADM_BOX_W - 2))
    clear || true
    printf '\n  %s [%s]\n  =================\n' "$(sd_t theme_label)" "$(sd_t menu_word)"
    current="$(adm_first_line_file /etc/socksdeck/menu-theme)"
    if [[ -z "$current" ]]; then current="neon"; fi
    printf '  Tema actual: %s\n' "$current"
    adm_box_top "┌" "┐"
    adm_box_row "Tema" "$ADM_THEME"
    adm_box_top "└" "┘"
    printf '\n  1) %s\n' "$(sd_t theme_neon)"
    printf '  2) %s\n' "$(sd_t theme_blue)"
    printf '  3) %s\n' "$(sd_t theme_green)"
    printf '  4) %s\n' "$(sd_t theme_amber)"
    printf '  5) %s\n' "$(sd_t theme_red)"
    printf '  6) %s\n' "$(sd_t theme_mono)"
    printf '  0) Volver al menú principal\n'
    if ! read -r -p 'Selecciona una opción: ' c; then break; fi
    case "$c" in
      1) theme="neon" ;;
      2) theme="azul" ;;
      3) theme="verde" ;;
      4) theme="ambar" ;;
      5) theme="rojo" ;;
      6) theme="mono" ;;
      0|q|Q) break ;;
      *) echo 'Opción no válida.'; sleep 1; continue ;;
    esac
    export SOCKSDECK_MENU_THEME="$theme"
    adm_init_colors
    if adm_is_preview; then
      printf '%s: %s (%s)\n' "$(sd_t preview_word)" "$(sd_t preview_note)" "$theme"
    else
      install -d -m 0755 /etc/socksdeck || true
      printf '%s\n' "$theme" > /etc/socksdeck/menu-theme || true
      chmod 0644 /etc/socksdeck/menu-theme 2>/dev/null || true
      printf 'Tema aplicado: %s (guardado en /etc/socksdeck/menu-theme)\n' "$theme"
    fi
    adm_wait_enter
  done
}

# ── Instalar bot (Telegram, Python stdlib + systemd) ───────────────
adm_bot_install() {
  if adm_preview_guard; then adm_wait_enter; return; fi
  local token="" admin_id="" pybin="" pybin_path=""
  clear || true
  printf '\n  %s [%s]\n  ==================\n' "$(sd_t install_bot_label)" "$(sd_t menu_word)"
  read -r -s -p 'Token del bot de Telegram (@BotFather): ' token || token=""
  printf '\n'
  if [[ -z "$token" ]]; then echo 'Token vacío; instalación cancelada.'; adm_wait_enter; return; fi
  read -r -p 'Chat ID del administrador (Enter = sin restricción inicial): ' admin_id || admin_id=""
  pybin=""
  if command -v python3 >/dev/null 2>&1 && python3 -c 'pass' >/dev/null 2>&1; then pybin="python3"; pybin_path="$(command -v python3)";
  elif command -v python >/dev/null 2>&1; then pybin="python"; pybin_path="$(command -v python)"; fi
  if [[ -z "$pybin" ]]; then echo 'Python no disponible; instala python3 desde Paquetes y herramientas.'; adm_wait_enter; return; fi
  install -d -m 0755 /etc/socksdeck /usr/local/sbin || true
  ( umask 077; printf 'TELEGRAM_BOT_TOKEN=%s\nSOCKSDECK_BOT_ADMIN_CHAT_ID=%s\n' "$token" "$admin_id" > /etc/socksdeck/bot.env )
  chmod 0600 /etc/socksdeck/bot.env 2>/dev/null || true
  cat > /usr/local/sbin/socksdeck-bot <<'PYEOF'
#!/usr/bin/env python3
import json, os, subprocess, time, urllib.request
TOKEN = os.environ.get("TELEGRAM_BOT_TOKEN", "").strip()
ADMIN = os.environ.get("SOCKSDECK_BOT_ADMIN_CHAT_ID", "").strip()

def api(method, payload=None):
    data = json.dumps(payload).encode() if payload else None
    headers = {"Content-Type": "application/json"} if payload else {}
    req = urllib.request.Request("https://api.telegram.org/bot" + TOKEN + "/" + method, data=data, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return json.load(r)
    except Exception as e:
        print("telegram api error", method, e, flush=True)
        return {}

def send(chat, text):
    api("sendMessage", {"chat_id": chat, "text": text[:4000], "disable_web_page_preview": True})

def run(cmd):
    try:
        out = subprocess.run(cmd, capture_output=True, text=True, timeout=15)
        return (out.stdout or out.stderr or "(sin salida)").strip()
    except Exception as e:
        return "error: " + str(e)

def ssh_count():
    n = 0
    try:
        for line in open("/etc/passwd", encoding="utf-8", errors="ignore"):
            p = line.rstrip("\n").split(":")
            if len(p) >= 7 and p[2].isdigit() and 1000 <= int(p[2]) < 60000 and "nologin" not in p[6] and not p[6].endswith("false"):
                n += 1
    except Exception:
        return "?"
    return str(n)

def handle(chat, text):
    if ADMIN and str(chat) != ADMIN:
        send(chat, "No autorizado. Tu chat id es: " + str(chat))
        return
    parts = text.strip().split()
    if not parts:
        return
    c = parts[0].lower()
    if c in ("/start", "/help"):
        send(chat, "SocksDeck Bot\n/status - estado de la API\n/uptime - uptime\n/df - disco\n/users - cuentas SSH\n/id - tu chat id")
    elif c == "/id":
        send(chat, "Tu chat id: " + str(chat))
    elif c == "/status":
        send(chat, "SocksDeck API: " + run(["systemctl", "is-active", "socksdeck-api.service"]) + "\nHost: " + run(["hostname"]))
    elif c == "/uptime":
        send(chat, run(["uptime"]))
    elif c == "/df":
        send(chat, run(["df", "-h", "/"]))
    elif c == "/users":
        send(chat, "Cuentas SSH: " + ssh_count())
    else:
        send(chat, "Comando no reconocido. /help")

def main():
    offset = None
    while True:
        if not TOKEN:
            print("TELEGRAM_BOT_TOKEN no configurado", flush=True)
            time.sleep(60)
            continue
        payload = {"timeout": 25}
        if offset is not None:
            payload["offset"] = offset
        res = api("getUpdates", payload)
        updates = res.get("result") or []
        if not updates:
            time.sleep(2)
            continue
        for upd in updates:
            try:
                offset = int(upd.get("update_id", 0)) + 1
            except Exception:
                pass
            msg = upd.get("message") or {}
            chat = ((msg.get("chat") or {}).get("id"))
            text = msg.get("text") or ""
            if chat is not None and text:
                handle(chat, text)

if __name__ == "__main__":
    main()
PYEOF
  chmod 0755 /usr/local/sbin/socksdeck-bot 2>/dev/null || true
  if ! "$pybin" -m py_compile /usr/local/sbin/socksdeck-bot; then
    echo 'El bot no compila (py_compile); no se instala el servicio.'
    adm_wait_enter; return
  fi
  cat > /etc/systemd/system/socksdeck-bot.service <<EOF
[Unit]
Description=SocksDeck Telegram Bot
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
EnvironmentFile=-/etc/socksdeck/bot.env
ExecStart=${pybin_path} /usr/local/sbin/socksdeck-bot
Restart=on-failure
RestartSec=5
User=root

[Install]
WantedBy=multi-user.target
EOF
  chmod 0644 /etc/systemd/system/socksdeck-bot.service 2>/dev/null || true
  systemctl daemon-reload >/dev/null 2>&1 || true
  if systemctl enable --now socksdeck-bot.service >/dev/null 2>&1; then
    echo "Bot instalado y en marcha (estado: $(adm_estado_es "$(adm_service_state socksdeck-bot.service)"))."
  else
    echo 'Bot escrito, pero el servicio no arrancó: revisa journalctl -u socksdeck-bot.'
  fi
  adm_wait_enter
}

adm_install_bot_menu() {
  local c=""
  while true; do
    clear || true
    printf '\n  %s [%s]\n  ==================\n' "$(sd_t install_bot_label)" "$(sd_t menu_word)"
    printf '  Bot de Telegram: %s\n' "$(adm_estado_es "$(adm_service_state socksdeck-bot.service)")"
    printf '  Config: %s\n' "$([[ -r /etc/socksdeck/bot.env ]] && echo /etc/socksdeck/bot.env || echo 'no instalada')"
    printf '\n  1) Instalar/configurar bot\n'
    printf '  2) Ver estado del servicio\n'
    printf '  3) Reiniciar bot\n'
    printf '  4) Ver configuración (token oculto)\n'
    printf '  0) Volver al menú principal\n'
    if ! read -r -p 'Selecciona una opción: ' c; then break; fi
    case "$c" in
      1) adm_bot_install ;;
      2) (systemctl --no-pager status socksdeck-bot.service 2>/dev/null || echo 'Servicio socksdeck-bot no encontrado.') || true; adm_wait_enter ;;
      3) systemctl restart socksdeck-bot.service && echo 'Bot reiniciado.' || true; adm_wait_enter ;;
      4)
        if [[ -r /etc/socksdeck/bot.env ]]; then sed 's/^TELEGRAM_BOT_TOKEN=.*/TELEGRAM_BOT_TOKEN=****/' /etc/socksdeck/bot.env; else echo 'Sin configuración todavía.'; fi
        adm_wait_enter ;;
      0|q|Q) break ;;
      *) echo 'Opción no válida.'; sleep 1 ;;
    esac
  done
}

# ── Bucle principal ───────────────────────────────────────────────
while true; do
  clear || true
  adm_main_header
  printf '\n'
  adm_main_menu_box
  adm_main_footer
  printf '\n'
  read -r -p "${ADM_C_PROMPT}Selecciona una opción: ${ADM_C_RESET}" choice || exit 0
  case "$choice" in
    01) adm_ssh_menu ;;
    02) adm_protocol_menu vmess ;;
    03) adm_protocol_menu vless ;;
    04) adm_protocol_menu trojan ;;
    05) adm_seting_menu ;;
    06) adm_trial_menu ;;
    07) adm_backup_menu ;;
    08) adm_add_host ;;
    09) adm_running_menu ;;
    10) adm_ws_port_menu ;;
    11) adm_install_bot_menu ;;
    12) adm_bandwith_menu ;;
    13) adm_menu_theme_menu ;;
    14) /usr/local/sbin/socksdeck-update || true; adm_wait_enter ;;
    1) systemctl --no-pager --full status socksdeck-api.service || true; adm_wait_enter ;;
    2) /usr/local/sbin/socksdeck-update || true; adm_wait_enter ;;
    3) journalctl -u socksdeck-api.service -n 100 --no-pager || true; adm_wait_enter ;;
    4) systemctl restart socksdeck-api.service && echo 'ADM reiniciado.'; adm_wait_enter ;;
    5)
      if [[ -x /root/adm/panel/modules/metodos.sh || -f /root/adm/panel/modules/metodos.sh ]]; then
        bash /root/adm/panel/modules/metodos.sh || true
      else
        echo 'Módulo Métodos no instalado. Reinstalá con el instalador actualizado o ejecutá licencia/install.sh.'
        sleep 2
      fi
      ;;
    6) bash /usr/local/share/socksdeck-autoscript/socksdeck-adm || true ;;
    7) adm_optimize_vps ;;
    8) adm_change_ssh_key ;;
    9) adm_host_test ;;
    0|q|Q) exit 0 ;;
    *) echo 'Opción no válida.'; sleep 1 ;;
  esac
done
