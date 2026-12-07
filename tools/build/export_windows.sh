#!/usr/bin/env bash
# Exports the Windows x86_64 build (single .exe with embedded data pack) and a
# separate .pck that can be smoke-tested on Linux with the editor binary.
# Requires Godot 4.7.2 with the 4.7.2 Windows export templates installed.
#   bash tools/build/export_windows.sh [release|debug]
set -euo pipefail
cd "$(dirname "$0")/../.."
MODE="${1:-release}"
GODOT="${GODOT:-godot}"
OUT="build/windows"
mkdir -p "$OUT" build/pck
"$GODOT" --headless --path . --import >/dev/null 2>&1 || true
if [ "$MODE" = "debug" ]; then
  "$GODOT" --headless --path . --export-debug "Windows Desktop" "$OUT/DeadCity.exe"
else
  "$GODOT" --headless --path . --export-release "Windows Desktop" "$OUT/DeadCity.exe"
fi
"$GODOT" --headless --path . --export-pack "Windows Desktop" build/pck/DeadCity.pck
ls -la "$OUT" build/pck
echo "Smoke-test the pack: $GODOT --headless --main-pack build/pck/DeadCity.pck --quit-after 300 -- --quickstart"
