#!/bin/sh
set -eu
cd "$(dirname "$0")"
swift build -c release
app=".build/Toller.app"
bin=$(swift build -c release --show-bin-path)
mkdir -p "$app/Contents/MacOS" "$app/Contents/Frameworks" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/LICENSE-llama.txt "$app/Contents/Resources/"
icons=".build/Toller.iconset"
mkdir -p "$icons"
for size in 16 32 128 256 512; do
    retina=$((size * 2))
    sips -s format png -z "$size" "$size" Resources/Toller.svg --out "$icons/icon_${size}x${size}.png" >/dev/null
    sips -s format png -z "$retina" "$retina" Resources/Toller.svg --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$app/Contents/Resources/Toller.icns"
sips -s format png Resources/TollerMenu.svg --out "$app/Contents/Resources/TollerMenu@2x.png" >/dev/null
sips -s format png -z 18 18 Resources/TollerMenu.svg --out "$app/Contents/Resources/TollerMenu.png" >/dev/null
ditto "$bin/llama.framework" "$app/Contents/Frameworks/llama.framework"
codesign --force --sign - "$app/Contents/Frameworks/llama.framework"
cp "$bin/Toller" "$app/Contents/MacOS/Toller"
install_name_tool -add_rpath @executable_path/../Frameworks "$app/Contents/MacOS/Toller"
codesign --force --sign - "$app"
printf 'Built %s/%s\n' "$PWD" "$app"
