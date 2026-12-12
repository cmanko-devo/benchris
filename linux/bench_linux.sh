#!/usr/bin/env bash
# Wrapper: verifica dependencias y ejecuta el benchmark de Linux.
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
command -v python3 >/dev/null || { echo "Falta python3 (sudo apt install python3)"; exit 1; }
for t in wmctrl xdotool; do
  command -v "$t" >/dev/null || echo "Sugerido: sudo apt install $t (deteccion de ventanas / Ctrl+S)"
done
exec python3 "$DIR/bench_linux.py" "$@"
