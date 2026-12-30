#!/usr/bin/env bash
# SocksDeck ADM — Aplica la configuración vigente reiniciando los servicios.
# Los reconciliadores del backend regeneran las configs de 3proxy/Xray/sing-box
# al arrancar; los motores recargan su configuración al reiniciarse.
set -Euo pipefail
IFS=$'\n\t'

cd "$(dirname -- "$0")"
source ./common/utils.sh

sd_init_colors

sd_banner
echo ""
echo "  ${sd_white}${sd_bold}APLICANDO CONFIGURACIÓN${sd_reset}"
echo ""

API_BASE="http://127.0.0.1:5080"
changed=0

if systemctl cat socksdeck-api >/dev/null 2>&1; then
  if systemctl restart socksdeck-api 2>/dev/null; then
    sd_info "API/panel reiniciado (reconciliación de configuración en curso)"
    for _ in {1..15}; do
      if curl -fsS --max-time 2 "$API_BASE/health/live" >/dev/null 2>&1; then
        sd_info "API saludable"
        break
      fi
      sleep 1
    done
    changed=1
  else
    sd_warn "No se pudo reiniciar socksdeck-api; revisa 'systemctl status socksdeck-api'"
  fi
fi

for unit in socksdeck-3proxy socksdeck-xray socksdeck-sing-box; do
  if systemctl cat "$unit" >/dev/null 2>&1; then
    if systemctl is-active --quiet "$unit" 2>/dev/null; then
      if systemctl restart "$unit" 2>/dev/null; then
        sd_info "$unit reiniciado"
        changed=1
      else
        sd_warn "No se pudo reiniciar $unit"
      fi
    else
      sd_warn "$unit está inactivo; no se reinició"
    fi
  fi
done

echo ""
if [[ "$changed" -eq 1 ]]; then
  echo "  ${sd_emerald}${sd_bold}✓ Configuración aplicada${sd_reset}"
else
  sd_warn "No se pudo aplicar la configuración (ningún servicio disponible)"
fi
echo ""
