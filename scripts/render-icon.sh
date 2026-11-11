#!/usr/bin/env bash
# Rendert das Kopfstimme-App-Icon reproduzierbar aus den SVG-Quellen in Design/Icon.
#
#   scripts/render-icon.sh
#
# Benötigt: rsvg-convert (librsvg ≥ 2.50) und ImageMagick (convert).
#
# Quellen:
#   Design/Icon/layers/{background,head,wave}.svg   – die drei Ebenen (1024×1024)
#   Design/Icon/variant-{light,dark,tinted}.svg     – Kompositionen, referenzieren die Ebenen
#   Design/Icon/mask-squircle.svg                   – Squircle nur für die Vorschau
# Ausgabe:
#   Design/Icon/AppIcon{,-dark,-tinted}-1024.png, Design/Icon/preview.png
#   App/Resources/Assets.xcassets/AppIcon.appiconset/*.png
#   Design/Icon/Kopfstimme.icon/Assets/*.svg (Kopie der Ebenen für Icon Composer)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ICON="$ROOT/Design/Icon"
SET="$ROOT/App/Resources/Assets.xcassets/AppIcon.appiconset"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

for tool in rsvg-convert convert; do
  command -v "$tool" >/dev/null || { echo "Fehlt: $tool" >&2; exit 1; }
done

svg() { # svg <quelle> <breite> <ziel>
  rsvg-convert --width "$2" --height "$2" --keep-aspect-ratio "$1" -o "$3"
}

echo "→ iOS-Varianten (1024, deckend, ohne Alpha)"
# rsvg-convert relativ zur Quelle aufrufen, damit layers/*.svg gefunden werden.
cd "$ICON"
for v in light dark tinted; do
  svg "variant-$v.svg" 1024 "$TMP/$v.png"
done
convert "$TMP/light.png"  -background "#3D7BFA" -alpha remove -alpha off -strip "$ICON/AppIcon-1024.png"
convert "$TMP/dark.png"   -background "#0C0812" -alpha remove -alpha off -strip "$ICON/AppIcon-dark-1024.png"
convert "$TMP/tinted.png" -background black -alpha remove -alpha off -colorspace Gray -strip "$ICON/AppIcon-tinted-1024.png"

mkdir -p "$SET"
cp "$ICON/AppIcon-1024.png"        "$SET/AppIcon-1024.png"
cp "$ICON/AppIcon-dark-1024.png"   "$SET/AppIcon-dark-1024.png"
cp "$ICON/AppIcon-tinted-1024.png" "$SET/AppIcon-tinted-1024.png"

echo "→ macOS-Icons (824er Rundrechteck im 1024er Raster, Schlagschatten)"
svg "variant-light.svg" 824 "$TMP/mac-art.png"
convert -size 824x824 xc:none -fill white -draw "roundrectangle 0,0 823,823 185,185" "$TMP/mac-mask.png"
convert "$TMP/mac-art.png" "$TMP/mac-mask.png" -alpha off -compose CopyOpacity -composite "$TMP/mac-shape.png"
# Schatten: weich, leicht nach unten versetzt (macOS-Icon-Raster)
convert "$TMP/mac-shape.png" -background black -shadow 32x14+0+0 "$TMP/mac-shadow.png"
convert -size 1024x1024 xc:none \
  \( "$TMP/mac-shadow.png" \) -gravity center -geometry +0+12 -composite \
  \( "$TMP/mac-shape.png" \)  -gravity center -geometry +0+0  -composite \
  "$TMP/mac-1024.png"
for s in 16 32 128 256 512; do
  convert "$TMP/mac-1024.png" -filter Lanczos -resize "${s}x${s}" -strip "$SET/mac-${s}.png"
  d=$((s * 2))
  convert "$TMP/mac-1024.png" -filter Lanczos -resize "${d}x${d}" -strip "$SET/mac-${s}@2x.png"
done

echo "→ Vorschau"
svg "mask-squircle.svg" 1024 "$TMP/squircle.png"
masked() { # masked <quelle-png> <größe> <ziel>
  convert "$1" -filter Lanczos -resize "$2x$2" \
    \( "$TMP/squircle.png" -filter Lanczos -resize "$2x$2" -alpha extract \) \
    -alpha off -compose CopyOpacity -composite "$3"
}
row() { # row <variante> <hintergrund> <ziel>
  local parts=()
  for s in 1024 180 120 58; do
    masked "$2" "$s" "$TMP/$1-$s.png"
    parts+=("$TMP/$1-$s.png")
  done
  convert -background none "${parts[@]}" -gravity center +smush 64 \
    -background "$3" -gravity center -extent "$(( 1024 + 180 + 120 + 58 + 3*64 + 128 ))x1152" "$4"
}
row light "$ICON/AppIcon-1024.png"        "#F2F2F7" "$TMP/row-light.png"
row dark  "$ICON/AppIcon-dark-1024.png"   "#1C1C1E" "$TMP/row-dark.png"
row tint  "$ICON/AppIcon-tinted-1024.png" "#000000" "$TMP/row-tinted.png"
convert "$TMP/row-light.png" "$TMP/row-dark.png" "$TMP/row-tinted.png" -append -strip "$ICON/preview.png"

echo "→ Icon-Composer-Assets synchronisieren"
if [ -d "$ICON/Kopfstimme.icon" ]; then
  mkdir -p "$ICON/Kopfstimme.icon/Assets"
  # Icon Composer steuert Transparenz selbst (translucency) → Kopf hier voll deckend.
  sed 's/<g opacity="[0-9.]*">/<g>/' "$ICON/layers/head.svg" > "$ICON/Kopfstimme.icon/Assets/head.svg"
  cp "$ICON/layers/wave.svg" "$ICON/Kopfstimme.icon/Assets/wave.svg"
fi

echo "Fertig."
