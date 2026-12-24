#!/usr/bin/env bash
set -Eeuo pipefail
if [[ "$EUID" -ne 0 ]]; then echo "Ejecuta: sudo socksdeck-adm" >&2; exit 77; fi
while true; do
  clear || true
  printf '\n  SOCKSDECK VPS ADM\n'
  printf '  ================================\n'
  printf '  1) Estado del ADM y servicios\n'
  printf '  2) Actualizar ADM (panel + API)\n'
  printf '  3) Ver logs del ADM\n'
  printf '  4) Reiniciar ADM\n'
  printf '  5) Métodos (aprovisionamiento VPS)\n'
  printf '  0) Salir\n\n'
  read -r -p 'Selecciona una opción: ' choice
  case "$choice" in
    1) systemctl --no-pager --full status socksdeck-api.service || true; read -r -p 'Enter para continuar...' _ ;;
    2) /usr/local/sbin/socksdeck-update; read -r -p 'Enter para continuar...' _ ;;
    3) journalctl -u socksdeck-api.service -n 100 --no-pager || true; read -r -p 'Enter para continuar...' _ ;;
    4) systemctl restart socksdeck-api.service && echo 'ADM reiniciado.'; read -r -p 'Enter para continuar...' _ ;;
    5)
      if [[ -x /root/adm/panel/modules/metodos.sh || -f /root/adm/panel/modules/metodos.sh ]]; then
        bash /root/adm/panel/modules/metodos.sh
      else
        echo 'Módulo Métodos no instalado. Reinstalá con el instalador actualizado o ejecutá licencia/install.sh.'
        sleep 2
      fi
      ;;
    6)
      bash /c/Users/premier/Desktop/SocksDeck/SocksDeck-Platform/scripts/autoscript/socksdeck-adm
      ;;
    0|q|Q) exit 0 ;;
    *) echo 'Opción no válida.'; sleep 1 ;;
  esac
done
