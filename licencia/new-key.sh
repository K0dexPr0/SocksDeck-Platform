#!/usr/bin/env bash
# Genera claves de licencia ADM e insértalas en la base SQLite de la oficina.
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
DB="${SCRIPT_DIR}/server/db.sqlite"
PLAN="basic"
SLOTS="1"
EXPIRES=""
COUNT="1"

usage() {
  cat <<'EOF'
Genera una o más claves de licencia ADM y las inserta en la base SQLite de la oficina.

Uso:
  bash licencia/new-key.sh [opciones]

Opciones:
  --plan NAME       Plan de la clave (por defecto: basic)
  --slots N         Máximo de activaciones/IPs simultáneas (por defecto: 1)
  --expires DATE    Caducidad en formato YYYY-MM-DD (por defecto: sin caducidad)
  --db PATH         Ruta de la base SQLite (por defecto: licencia/server/db.sqlite)
  --count N         Número de claves a generar (por defecto: 1)
  --help            Muestra esta ayuda

Cada clave tiene el formato ADM-XXXX-XXXX-XXXX, donde cada X es un carácter
alfanumérico aleatorio (A-Z o 0-9). Guárdala en un lugar seguro: es el secreto
compartido entre la oficina de licencias y la VPS instalada.
EOF
}

while (($#)); do
  case "$1" in
    --plan) PLAN="${2:?falta valor para --plan}"; shift 2 ;;
    --slots) SLOTS="${2:?falta valor para --slots}"; shift 2 ;;
    --expires) EXPIRES="${2:?falta valor para --expires}"; shift 2 ;;
    --db) DB="${2:?falta valor para --db}"; shift 2 ;;
    --count) COUNT="${2:?falta valor para --count}"; shift 2 ;;
    --help|-h) usage; exit 0 ;;
    *) echo "Opción desconocida: $1" >&2; exit 64 ;;
  esac
done

PYTHON_BIN=""
for _py in python3 python; do
  if command -v "$_py" >/dev/null 2>&1 && "$_py" --version >/dev/null 2>&1; then PYTHON_BIN="$_py"; break; fi
done
[[ -n "$PYTHON_BIN" ]] || { echo "python3 es requerido" >&2; exit 1; }

export SD_DB="$DB" SD_SCHEMA="${SCRIPT_DIR}/schema.sql" SD_PLAN="$PLAN" SD_SLOTS="$SLOTS" SD_EXPIRES="$EXPIRES" SD_COUNT="$COUNT"
"$PYTHON_BIN" - <<'PY'
import os
import re
import secrets
import sqlite3
import string

db_path = os.environ["SD_DB"]
schema_path = os.environ["SD_SCHEMA"]
plan = os.environ["SD_PLAN"]
slots_raw = os.environ["SD_SLOTS"]
expires = os.environ["SD_EXPIRES"]
count_raw = os.environ["SD_COUNT"]

try:
    slots = int(slots_raw)
    count = int(count_raw)
except ValueError:
    raise SystemExit("ERROR: --slots y --count deben ser números enteros")
if slots < 1:
    raise SystemExit("ERROR: --slots debe ser >= 1")
if count < 1:
    raise SystemExit("ERROR: --count debe ser >= 1")
if expires and not re.fullmatch(r"\d{4}-\d{2}-\d{2}", expires):
    raise SystemExit("ERROR: --expires debe tener formato YYYY-MM-DD")

os.makedirs(os.path.dirname(db_path) or ".", exist_ok=True)
conn = sqlite3.connect(db_path)
conn.execute("PRAGMA foreign_keys = ON")
if os.path.isfile(schema_path):
    with open(schema_path, encoding="utf-8") as fh:
        conn.executescript(fh.read())
conn.commit()

alphabet = string.ascii_uppercase + string.digits

def make_key() -> str:
    groups = ["".join(secrets.choice(alphabet) for _ in range(4)) for _ in range(3)]
    return "ADM-" + "-".join(groups)

for _ in range(count):
    for _attempt in range(20):
        key = make_key()
        try:
            conn.execute(
                "INSERT INTO keys (key, plan, slots, expires) VALUES (?, ?, ?, ?)",
                (key, plan, slots, expires or None),
            )
            conn.commit()
            print(key)
            break
        except sqlite3.IntegrityError:
            continue
    else:
        raise SystemExit("ERROR: no se pudo generar una clave única")
conn.close()
PY
