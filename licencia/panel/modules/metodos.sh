#!/usr/bin/env bash
cd "$(dirname "$0")/.." || exit 1
B=modules/metodos
while :; do
  clear
  printf '\n  \e[1;36mMetodos\e[0m\n\n'
  printf '  1) Aprovisionar todo      2) Certificado\n  3) Ruta SNI\n'
  printf '  4) Payload                5) Test de metodo\n  6) Rotacion\n'
  printf '  7) Backup / mudanza       8) Monitor\n  9) Desinstalar\n  0) Volver\n\n  Opcion: '
  read -r o < /dev/tty || exit 0
  case "$o" in
    1) bash "$B/00-deps.sh" && bash "$B/10-hardening.sh" && bash "$B/40-dropbear.sh" && bash "$B/60-squid.sh" && bash "$B/70-udpgw.sh";;
    2) printf '  Host: '; read -r h < /dev/tty; bash "$B/20-certs.sh" --host "$h";;
    3) bash "$B/30-sni-router.sh" --lista; printf '  Host: '; read -r h < /dev/tty
       printf '  Backend local: '; read -r p < /dev/tty; bash "$B/30-sni-router.sh" --add "$h" "$p";;
    4) bash "$B/94-payloads.sh" --listar; printf '  Operador: '; read -r op < /dev/tty
       printf '  Usuario: '; read -r u < /dev/tty; bash "$B/94-payloads.sh" --generar "$op" "$u" --qr;;
    5) printf '  Host: '; read -r h < /dev/tty; bash "$B/95-test.sh" "$h";;
    6) bash "$B/96-rotacion.sh";;
    7) bash "$B/97-mudanza.sh" --exportar;;
    8) bash "$B/92-monitor.sh"; cat /root/adm/estado/metrica.json 2>/dev/null;;
    9) bash "$B/98-desinstalar.sh";;
    0) exit 0;;
  esac
  printf '\n  Enter...'; read -r _ < /dev/tty
done
