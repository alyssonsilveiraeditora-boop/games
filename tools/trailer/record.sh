#!/usr/bin/env bash
# Records trailer shots with the engine's Movie Maker at 1920x1080, 30 fps.
#   bash tools/trailer/record.sh OUT_DIR [shot ...]
# With no shot names it records every shot in tools/trailer/edit.json.
# Needs xvfb-run (no real display) and the project imported once.
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT="${1:?usage: record.sh OUT_DIR [shot ...]}"
shift || true
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
SHOTS=("$@")
if [ ${#SHOTS[@]} -eq 0 ]; then
	mapfile -t SHOTS < <(python3 -c "import json;print('\n'.join(dict.fromkeys(c['shot'] for c in json.load(open('tools/trailer/edit.json'))['clips'] if c.get('shot'))))")
fi
# Movie Maker records at the window size of the run; a temporary
# override.cfg sets 1920x1080 without touching project.godot.
if [ -e override.cfg ]; then
	echo "override.cfg already exists; refusing to overwrite it" >&2
	exit 1
fi
trap 'rm -f override.cfg' EXIT
printf '[display]\n\nwindow/size/window_width_override=1920\nwindow/size/window_height_override=1080\n' > override.cfg
for s in "${SHOTS[@]}"; do
	echo "== $s"
	xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . --rendering-driver opengl3 \
		--write-movie "$OUT/$s.avi" --fixed-fps 30 \
		-s res://tools/trailer/trailer_game.gd -- --shot="$s" --out="$OUT" 2>&1 \
		| grep -E "trailer:|SCRIPT ERROR|ERROR: trailer|Parse Error|frames at" || true
done
