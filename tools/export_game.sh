#!/usr/bin/env bash
# Build a standalone Avebox and lay out the asset folders next to the binary.
#
#     ./tools/export_game.sh                 # Windows (default preset)
#     ./tools/export_game.sh "Linux/X11"     # Linux binary
#
# Output:
#     export/Avebox.exe        (or export/Avebox.x86_64)
#     export/maps/*.tscn       editable map scenes
#     export/models/*          raw source models for mappers
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PRESET="${1:-Windows Desktop}"
OUT_DIR="$ROOT/export"

case "$PRESET" in
	"Linux/X11") OUT="$OUT_DIR/Avebox.x86_64" ;;
	*)           OUT="$OUT_DIR/Avebox.exe" ;;
esac

mkdir -p "$OUT_DIR"

echo "==> export: $PRESET -> $OUT"
godot3-bin --path "$ROOT" --export "$PRESET" "$OUT"

DEST="$(dirname "$OUT")"
echo "==> copy maps -> $DEST/maps"
rm -rf "$DEST/maps"
mkdir -p "$DEST/maps"
cp -a "$ROOT/maps/." "$DEST/maps/"

echo "==> copy models -> $DEST/models"
rm -rf "$DEST/models"
mkdir -p "$DEST/models"
# Keep the raw assets (and their .import metadata) out of the packed build's
# way; the engine uses its packed resources, while mappers can open these.
cp -a "$ROOT/assets/models/." "$DEST/models/"

echo "==> done"
du -sh "$DEST/maps" "$DEST/models" 2>/dev/null || true
