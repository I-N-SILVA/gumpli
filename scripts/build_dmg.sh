#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
PACKAGING_PYTHON="${PACKAGING_PYTHON:-}"
if [[ -z "$PACKAGING_PYTHON" ]]; then
  for candidate in python3.12 python3.13 python3.14 python3.11 python3; do
    if command -v "$candidate" >/dev/null && "$candidate" -c 'import sys; assert sys.version_info >= (3,11)' 2>/dev/null; then
      PACKAGING_PYTHON="$(command -v "$candidate")"; break
    fi
  done
fi
[[ -n "$PACKAGING_PYTHON" ]] || { echo 'Python 3.11+ is required to build the styled DMG.'; exit 1; }
if [[ ! -x .build/dmg-tools/bin/python ]]; then "$PACKAGING_PYTHON" -m venv .build/dmg-tools; fi
.build/dmg-tools/bin/python -m pip install --disable-pip-version-check -q -r scripts/packaging-requirements.txt
args=(--app packaging/Gumpli.app)
if [[ -n "${DMG_PATH:-}" ]]; then args+=(--output "$DMG_PATH"); fi
.build/dmg-tools/bin/python scripts/build_dmg.py "${args[@]}"
