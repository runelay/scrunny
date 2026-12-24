#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="Scrunny"
IDENTITY="Scrunny Local"
LAYOUT=0

for ARG in "$@"; do
  case "$ARG" in
    --finder-layout) LAYOUT=1 ;;
    *) echo "Usage: $0 [--finder-layout]" >&2; exit 1 ;;
  esac
done

SCRUNNY_DEV=0 SKIP_INSTALL=1 ./build.sh

VERSION="$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)"
SYMBOLS="$HOME/Library/Developer/$APP_NAME/Symbols"
mkdir -p "$SYMBOLS"
cp "build/$APP_NAME.symbols" "$SYMBOLS/$APP_NAME-$VERSION"
DMG="build/$APP_NAME-$VERSION.dmg"
LATEST="build/$APP_NAME.dmg"

WORK="$(mktemp -d)"
MOUNT=""
cleanup() {
  if [ -n "$MOUNT" ] && [ -d "$MOUNT" ]; then
    hdiutil detach "$MOUNT" -quiet || hdiutil detach "$MOUNT" -force -quiet || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

STAGE="$WORK/stage"
mkdir -p "$STAGE"
cp -R "build/$APP_NAME.app" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG" "$LATEST"

if [ "$LAYOUT" = "1" ]; then
  mkdir -p "$STAGE/.background"
  xcrun swift Tools/MakeDMGBackground.swift "$STAGE/.background/background.tiff"
  hdiutil create -quiet -volname "$APP_NAME" -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$WORK/rw.dmg"
  MOUNT="/Volumes/$APP_NAME"
  hdiutil attach "$WORK/rw.dmg" -readwrite -noautoopen -mountpoint "$MOUNT" -quiet
  osascript <<EOF
tell application "Finder"
  tell disk "$APP_NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set bounds of container window to {200, 120, 840, 520}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 112
    set text size of viewOptions to 13
    set background picture of viewOptions to file ".background:background.tiff"
    set position of item "$APP_NAME.app" of container window to {170, 184}
    set position of item "Applications" of container window to {470, 184}
    update without registering applications
    delay 1
    close
  end tell
end tell
EOF
  sync
  hdiutil detach "$MOUNT" -quiet
  MOUNT=""
  hdiutil convert "$WORK/rw.dmg" -quiet -format UDZO -imagekey zlib-level=9 -o "$DMG"
else
  hdiutil create -quiet -volname "$APP_NAME" -srcfolder "$STAGE" -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov "$DMG"
fi

codesign --force -s "$IDENTITY" "$DMG"
codesign --verify --strict "$DMG"
echo "DMG signature: ok"

hdiutil verify -quiet "$DMG"
echo "hdiutil verify: ok"

MOUNT="$WORK/mount"
mkdir -p "$MOUNT"
hdiutil attach "$DMG" -readonly -nobrowse -noautoopen -mountpoint "$MOUNT" -quiet
codesign --verify --strict "$MOUNT/$APP_NAME.app"
echo "App signature: ok"
ARCHS="$(lipo -archs "$MOUNT/$APP_NAME.app/Contents/MacOS/$APP_NAME")"
case "$ARCHS" in
  *arm64*x86_64*|*x86_64*arm64*) echo "Architectures: $ARCHS" ;;
  *) echo "Error: not universal ($ARCHS)" >&2; exit 1 ;;
esac
[ "$(readlink "$MOUNT/Applications")" = "/Applications" ] && echo "Applications link: ok"
hdiutil detach "$MOUNT" -quiet
MOUNT=""

cp "$DMG" "$LATEST"
echo "$DMG ($(du -h "$DMG" | cut -f1 | tr -d ' '))"
echo "$LATEST"
shasum -a 256 "$DMG" | cut -d ' ' -f1
