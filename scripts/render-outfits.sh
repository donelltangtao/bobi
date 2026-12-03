#!/bin/bash
# render-outfits.sh — compile and run the Bobi outfit planche renderer
# NOT in CI. Run manually: bash scripts/render-outfits.sh
# Output: /tmp/bobi-outfits.png

set -e
cd "$(dirname "$0")/.."

SDK=$(xcrun --sdk macosx --show-sdk-path)

echo "Compiling renderer..."
swiftc \
  -parse-as-library \
  -sdk "$SDK" \
  -target arm64-apple-macosx15.0 \
  Bobi/Sources/BobiKit/IslandScreenGeometry.swift \
  Bobi/Sources/BobiKit/IslandTypes.swift \
  Bobi/Sources/BobiKit/BobiWardrobe.swift \
  Bobi/Sources/BobiKit/BotEngine.swift \
  Bobi/Sources/BobiKit/BobiOutfitDrawing.swift \
  scripts/RenderOutfits.swift \
  -framework AppKit \
  -framework SwiftUI \
  -o /tmp/bobi-render-outfits \
  2>&1

echo "Running renderer..."
/tmp/bobi-render-outfits
echo "Opening..."
open /tmp/bobi-outfits.png
