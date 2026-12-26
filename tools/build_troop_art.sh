#!/bin/sh
# Exports every troop .aseprite file into the sheet and resource the game loads.
set -eu
ROOT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)"
ASEPRITE_BIN="${ASEPRITE_BIN:-$HOME/Repos/aseprite/build/bin/aseprite}"
if [ ! -x "$ASEPRITE_BIN" ]; then
	printf 'Aseprite not found at %s. Set ASEPRITE_BIN.\n' "$ASEPRITE_BIN" >&2
	exit 1
fi
for source in "$ROOT_DIR"/village-assault/assets/troops/*.aseprite; do
	printf '==> %s\n' "$(basename "$source")"
	"$ASEPRITE_BIN" -b --script-param src="$source" --script "$ROOT_DIR/tools/art/export_troop.lua"
done
