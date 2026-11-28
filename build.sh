#!/bin/bash
# Builds AutoSymlink and packages build/AutoSymlink.app (ad-hoc signed).
#
#   ./build.sh            build only
#   ./build.sh install    build, copy to /Applications and launch
#
# Environment:
#   VERSION   marketing version written to the app (default: latest git tag, or 0.1.0-dev)
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${VERSION:-$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || true)}"
VERSION="${VERSION:-0.1.0-dev}"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 0)"

swift build -c release

APP="build/AutoSymlink.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/AutoSymlink" "$APP/Contents/MacOS/AutoSymlink"
cp Resources/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" \
                        -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP/Contents/Info.plist"
cp -R Resources/Localization/*.lproj "$APP/Contents/Resources/"

# App icon: build an .icns from the 1024 px master.
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  sips -z $size $size design/icon/AppIcon-light.png --out "$ICONSET/icon_${size}x${size}.png" > /dev/null
  sips -z $((size * 2)) $((size * 2)) design/icon/AppIcon-light.png --out "$ICONSET/icon_${size}x${size}@2x.png" > /dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

codesign --force --sign - "$APP"
echo "✔ Built $APP (version $VERSION, build $BUILD_NUMBER)"

if [[ "${1:-}" == "install" ]]; then
  osascript -e 'quit app "AutoSymlink"' 2> /dev/null || true
  rm -rf /Applications/AutoSymlink.app
  cp -R "$APP" /Applications/
  echo "✔ Installed /Applications/AutoSymlink.app"
  open /Applications/AutoSymlink.app
fi
