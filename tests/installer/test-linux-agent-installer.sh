#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "$0")/../.." && pwd)"
bash -n "$ROOT/deploy/installer/linux/install-agent.sh"
bash -n "$ROOT/deploy/installer/linux/uninstall-agent.sh"
bash "$ROOT/deploy/installer/linux/install-agent.sh" --help >/dev/null
bash "$ROOT/deploy/installer/linux/uninstall-agent.sh" --help >/dev/null
if bash "$ROOT/deploy/installer/linux/install-agent.sh" --unknown >/dev/null 2>&1; then
  echo 'Unknown installer argument was unexpectedly accepted.' >&2
  exit 1
fi
echo 'Linux agent installer contract tests passed.'
