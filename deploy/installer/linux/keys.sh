#!/usr/bin/env bash
# SocksDeck — Administración de claves de licencia (VPS maestra)
# Ubicación recomendada en la VPS maestra: /opt/socksdeck-licencia/keys.sh
set -eu

DB="${SOCKSDECK_LICENSE_DB:-/opt/socksdeck-licencia/server/db.sqlite}"

usage() {
  cat <<'EOF'
Uso: keys.sh {list|add|generate|revoke} [opciones]

  list                        Lista todas las claves (clave, plan, slots, expira, revocada)
  add KEY [PLAN] [SLOTS] [EXPIRA]
                              Añade una clave existente con el formato ADM-XXXX-XXXX-XXXX
                              PLAN por defecto: full; SLOTS por defecto: 1; EXPIRA YYYY-MM-DD
  generate [PLAN] [SLOTS] [EXPIRA]
                              Genera una clave aleatoria ADM-XXXX-XXXX-XXXX y la inserta
  revoke KEY                  Revoca (bloquea) una clave

Variables:
  SOCKSDECK_LICENSE_DB       Ruta a la base SQLite (por defecto la de la VPS maestra)
EOF
}

list_keys() {
  sqlite3 "$DB" "SELECT key, plan, slots, COALESCE(expires,'-'), CASE revoked WHEN 1 THEN 'SI' ELSE 'NO' END FROM keys ORDER BY id;"
}

add_key() {
  local key="${1:-}" plan="${2:-full}" slots="${3:-1}" expires="${4:-}"
  if [[ ! "$key" =~ ^ADM-[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}$ ]]; then
    echo "Formato de clave inválido: $key" >&2
    exit 1
  fi
  if [[ -n "$expires" ]]; then
    sqlite3 "$DB" "INSERT INTO keys (key, plan, slots, expires) VALUES ('$key', '$plan', $slots, '$expires');"
  else
    sqlite3 "$DB" "INSERT INTO keys (key, plan, slots, expires) VALUES ('$key', '$plan', $slots, NULL);"
  fi
  echo "Clave insertada: $key ($plan, ranuras=$slots, expira=${expires:-nunca})"
}

generate_key() {
  local plan="${1:-full}" slots="${2:-1}" expires="${3:-2027-12-31}"
  local rand key
  rand="$(openssl rand -hex 6 | tr -d '=' | tr 'a-f' 'A-Z' | cut -c1-12)"
  key="ADM-${rand:0:4}-${rand:4:4}-${rand:8:4}"
  add_key "$key" "$plan" "$slots" "$expires"
}

revoke_key() {
  local key="${1:-}"
  if [[ -z "$key" ]]; then echo "Falta la clave a revocar" >&2; exit 1; fi
  sqlite3 "$DB" "UPDATE keys SET revoked=1 WHERE key='$key';"
  echo "Clave revocada: $key"
}

cmd="${1:-}"
shift || true
case "$cmd" in
  list)     list_keys ;;
  add)      add_key "$@" ;;
  generate) generate_key "$@" ;;
  revoke)   revoke_key "$@" ;;
  *)        usage; exit 1 ;;
esac