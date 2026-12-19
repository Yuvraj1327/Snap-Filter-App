#!/usr/bin/env bash
# Regenerates the 15 bundled filter overlays + thumbnails from the vector prototypes in tool/filter_art/.
# Needs: flutter, cwebp (brew install webp). Output: assets/filters/{hairstyles,beards,thumbs}/*.webp
set -euo pipefail
cd "$(dirname "$0")/.."

flutter test tool/filter_art/generate_filter_art_test.dart

for dir in hairstyles beards thumbs; do
  mkdir -p "assets/filters/$dir"
  for png in build/filter_art/$dir/*.png; do
    name="$(basename "$png" .png)"
    # Overlays: lossy colour with a near-lossless alpha channel keeps edges clean and files small.
    cwebp -quiet -q 82 -alpha_q 95 -m 6 "$png" -o "assets/filters/$dir/$name.webp"
  done
done

mkdir -p ../docs/images
cp build/filter_art/preview_sheet.png ../docs/images/new_looks_15_filters.png
echo "Done:"; du -ch assets/filters/*/*.webp | tail -1
