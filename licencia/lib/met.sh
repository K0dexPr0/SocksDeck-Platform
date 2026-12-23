#!/usr/bin/env bash
# Núcleo compartido de los módulos de métodos.
MET_DIR="${MET_DIR:-/root/adm}"
EST="$MET_DIR/estado"
LOG="${LOG:-/tmp/adm-met.log}"
CFG="$MET_DIR/etc/metodos.conf"

mkest(){ install -d -m 700 "$EST"; }
ro(){ [ "$(id -u)" -eq 0 ] || { echo "root requerido"; exit 20; }; }
ej(){ echo "+ $*" >>"$LOG"; "$@" >>"$LOG" 2>&1; }

cfg(){ sed -n "s/^$1=//p" "$CFG" 2>/dev/null | head -1; }
portlibre(){ ! ss -lntu 2>/dev/null | awk '{print $5}' | grep -qE "[:.]$1$"; }
puerto_ok(){ [[ "$1" =~ ^[0-9]+$ ]] && [ "$1" -ge 1 ] && [ "$1" -le 65535 ]; }

# puerto permitido y libre, o aborta
reservar(){
  local p=$1 n=$2
  puerto_ok "$p" || { echo "puerto invalido: $p"; return 1; }
  [ -f "$EST/port.$p" ] && { echo "puerto $p ya asignado a $(cat "$EST/port.$p")"; return 1; }
  portlibre "$p" || { echo "puerto $p ocupado por otro proceso"; return 1; }
  printf '%s\n' "$n" > "$EST/port.$p"
}

liberar(){ local p=$1; rm -f "$EST/port.$p"; }

estado_set(){ mkdir -p "$EST/serv"; printf '%s %s\n' "$2" "$(date -u +%FT%TZ)" > "$EST/serv/$1"; }
estado_get(){ cut -d' ' -f1 "$EST/serv/$1" 2>/dev/null || echo desconocido; }

# salud por host: 0-100, con ventana movil
salud_add(){
  local h=$1 ok=$2 f="$EST/host.$(printf '%s' "$h" | tr '/:' '__')"
  local a b; read -r a b < <(cat "$f" 2>/dev/null || echo "0 0")
  ok=1; [ "$2" = 1 ] || ok=0
  a=$((a+ok)); b=$((b+1)); printf '%s %s\n' "$a" "$b" > "$f"
  [ "$b" -gt 20 ] && { a=$((a*18/20)); b=18; printf '%s %s\n' "$a" "$b" > "$f"; }
}
salud_get(){
  local f="$EST/host.$(printf '%s' "$1" | tr '/:' '__')" a b
  read -r a b < <(cat "$f" 2>/dev/null || echo "0 0")
  [ "${b:-0}" -eq 0 ] && { echo 0; return; }
  echo $(( a * 100 / b ))
}
