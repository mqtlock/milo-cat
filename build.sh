#!/bin/zsh
# Builds dist/Milo Cat.app (release, ad-hoc signed).
set -euo pipefail
cd "${0:A:h}"
swift build -c release --product MiloCat
bin="$(swift build -c release --show-bin-path)/MiloCat"
app="dist/Milo Cat.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/MiloCat"
cp Info.plist "$app/Contents/Info.plist"
set="$(mktemp -d)/AppIcon.iconset"; mkdir "$set"
"$bin" --icon "$set/icon_512x512@2x.png"
for s in 16 32 128 256 512; do
  sips -z $s $s "$set/icon_512x512@2x.png" --out "$set/icon_${s}x${s}.png" >/dev/null
  (( s < 512 )) && sips -z $((s*2)) $((s*2)) "$set/icon_512x512@2x.png" --out "$set/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$set" -o "$app/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "Built $app"
