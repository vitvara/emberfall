#!/bin/sh
# Make every 3D texture import with mipmaps and GPU (VRAM) compression, then reimport.
# The .import files are git-ignored, so a fresh clone (or a newly added texture pack) imports PNGs
# uncompressed and without mipmaps: distant trees, buildings and terrain then sample full-size textures
# (slow on the GPU, shimmering) and the game holds ~2.9 GB of textures instead of ~1.6 GB.
# UI images (assets/ui, the icon) are left alone: they are drawn 1:1 on screen.
#   ./tools/texture_imports.sh          fix the settings and reimport
cd "$(dirname "$0")/.."
GODOT="${GODOT:-$(command -v godot || echo "$HOME/Applications/Godot.app/Contents/MacOS/Godot")}"
n=0
for f in $(find assets \( -name "*.png.import" -o -name "*.jpg.import" \) -not -path "assets/ui/*" -not -path "assets/icon*"); do
  if grep -qE "^(mipmaps/generate=false|compress/mode=0)" "$f"; then
    sed -i.bak -e 's/^mipmaps\/generate=false/mipmaps\/generate=true/' -e 's/^compress\/mode=0/compress\/mode=2/' "$f" && rm -f "$f.bak"
    n=$((n + 1))
  fi
done
echo "texture imports fixed: $n"
[ "$n" -gt 0 ] && "$GODOT" --headless --path . --import >/dev/null 2>&1
echo "reimported"
