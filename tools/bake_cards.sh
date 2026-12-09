#!/bin/sh
# Bakes art/cards/*.svg (written by tools/draw_cards.py) to assets/cards/*.png with headless Chrome (Godot's SVG importer has no
# filters, and the art is all filters). The PNGs are committed, so only rerun after editing an SVG:
#   sh tools/bake_cards.sh && godot --headless --import
set -e
cd "$(dirname "$0")/.."
CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
for svg in art/cards/*.svg; do
  id=$(basename "$svg" .svg)
  size=$(sed -n 's/.*<svg[^>]* width="\([0-9]*\)" height="\([0-9]*\)".*/\1,\2/p' "$svg" | head -1)
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars --default-background-color=00000000 \
    --window-size="$size" --screenshot="$PWD/assets/cards/$id.png" "file://$PWD/$svg" >/dev/null 2>&1
  echo "baked $id ($size)"
done
