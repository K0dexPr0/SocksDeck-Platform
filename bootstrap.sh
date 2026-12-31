#!/usr/bin/env bash
# =============================================================================
# SocksDeck — Bootstrap de UN SOLO COMANDO para VPS fresca (Debian/Ubuntu)
#
#   curl -fsSL https://raw.githubusercontent.com/K0dexPr0/SocksDeck-Platform/main/bootstrap.sh | sudo bash
#
# Que hace:
#   1. Instala git/curl si faltan.
#   2. Clona (o actualiza) SocksDeck-Platform en /opt/SocksDeck-Platform.
#   3. Ejecuta setup-vps.sh, que instala Hiddify + todo el stack SOCKS,
#      crea el proxy, abre firewall, aplica, cura la suscripcion y verifica.
#
# Variables opcionales:
#   SOCKS_PORT=10808 SOCKS_USER=JoelDLC SOCKS_PASS=... VIS_PRESET=kodex
# =============================================================================
set -euo pipefail

REPO_URL="https://github.com/K0dexPr0/SocksDeck-Platform.git"
SRC_DIR="${SOCKSDECK_SRC:-/opt/SocksDeck-Platform}"
BRANCH="${SOCKSDECK_BRANCH:-main}"

if [ "$(id -u)" -ne 0 ]; then
  echo "[SocksDeck] Ejecuta como root:  curl -fsSL <url>/bootstrap.sh | sudo bash" >&2
  exit 77
fi

export DEBIAN_FRONTEND=noninteractive
if ! command -v git >/dev/null 2>&1 || ! command -v curl >/dev/null 2>&1; then
  echo "[SocksDeck] Instalando git/curl..."
  if command -v apt-get >/dev/null 2>&1; then
    apt-get update -qq || true
    apt-get install -y -qq ca-certificates git curl || true
  fi
fi

if [ -d "$SRC_DIR/.git" ]; then
  echo "[SocksDeck] Actualizando $SRC_DIR..."
  git -C "$SRC_DIR" fetch --depth 1 origin "$BRANCH" || true
  git -C "$SRC_DIR" reset --hard "origin/$BRANCH" || \
    git -C "$SRC_DIR" pull --ff-only || true
else
  echo "[SocksDeck] Clonando $REPO_URL -> $SRC_DIR"
  rm -rf "$SRC_DIR"
  git clone --depth 1 --branch "$BRANCH" "$REPO_URL" "$SRC_DIR"
fi

chmod +x "$SRC_DIR/setup-vps.sh" 2>/dev/null || true
exec bash "$SRC_DIR/setup-vps.sh" "$@"
