#!/usr/bin/env bash
# SocksDeck ADM — Aplica configuración del panel al sistema.
# Regenera configs de 3proxy, Xray, sing-box desde la base de datos.
set -Euo pipefail
IFS=$'\n\t'

cd "$(dirname -- "$0")"
source ./common/utils.sh

sd_init_colors

sd_banner
echo ""
echo "  ${sd_white}${sd_bold}APLICANDO CONFIGURACIÓN${sd_reset}"
echo ""

# Conectar con el backend .NET API local
API_BASE="http://127.0.0.1:5080"
HEALTH="$API_BASE/health/live"

if curl -fsS --max-time 5 "$HEALTH" >/dev/null 2>&1; then
  sd_info "API disponible, solicitando reconciliación..."
  
  # Solicitar reconciliación de 3proxy
  curl -fsS -X POST "$API_BASE/api/v1/tenant/proxy/3proxy/reconcile" >/dev/null 2>&1 && {
    sd_info "3proxy reconciliado"
  } || sd_warn "No se pudo reconciliar 3proxy"

  # Solicitar reconciliación de protocolos
  curl -fsS -X POST "$API_BASE/api/v1/tenant/protocols/reconcile" >/dev/null 2>&1 && {
    sd_info "Protocolos reconciliados"
  } || sd_warn "No se pudo reconciliar protocolos"

  echo ""
  echo "  ${sd_emerald}${sd_bold}✓ Configuración aplicada${sd_reset}"
else
  sd_warn "API no disponible en $API_BASE"
  echo ""
  echo "  La configuración se aplicará cuando la API esté en línea."
  echo "  Puedes reiniciar servicios con: systemctl restart socksdeck-api"
fi

echo ""