#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="Scrunny"
BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"
SDK="$(xcrun --show-sdk-path --sdk macosx)"
MIN_OS="13.0"

ARCHS=(arm64 x86_64)
if [ "${SCRUNNY_DEV:-0}" = "1" ]; then
  ARCHS=("$(uname -m)")
fi

source scripts/engine.sh
source scripts/webp.sh

IDENTITY="Scrunny Local"
DEFINES=""
if [ "${SCRUNNY_DEBUG:-0}" = "1" ]; then
  DEFINES="-DDEBUG"
fi

if ! security find-identity -p codesigning | grep -qF "\"$IDENTITY\""; then
  echo "Erro: a identidade de assinatura \"$IDENTITY\" não está no chaveiro de login." >&2
  echo "Sem ela o macOS esquece a permissão de Gravação de Tela a cada build. Build cancelado." >&2
  echo "Crie com: ./scripts/create-signing-identity.sh" >&2
  echo "Signing identity \"$IDENTITY\" not found. Create it with: ./scripts/create-signing-identity.sh" >&2
  exit 1
fi

mkdir -p "$BUILD_DIR"
find "$BUILD_DIR" -mindepth 1 -maxdepth 1 ! -name incremental -exec rm -rf {} +
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

MODE=(-whole-module-optimization)
if [ "${SCRUNNY_DEV:-0}" = "1" ]; then
  OBJECTS="$BUILD_DIR/incremental"
  mkdir -p "$OBJECTS"
  {
    printf '{"": {"swift-dependencies": "%s/module.swiftdeps"}' "$OBJECTS"
    for SOURCE in Sources/*.swift "${ENGINE_SOURCES[@]}"; do
      NAME="$(basename "$SOURCE" .swift)"
      printf ',\n"%s": {"object": "%s/%s.o", "swift-dependencies": "%s/%s.swiftdeps"}' "$SOURCE" "$OBJECTS" "$NAME" "$OBJECTS" "$NAME"
    done
    printf '}\n'
  } > "$OBJECTS/files.json"
  MODE=(-incremental -enable-batch-mode -j "$(sysctl -n hw.ncpu)" -output-file-map "$OBJECTS/files.json")
fi

compile() {
  xcrun swiftc -Osize "${MODE[@]}" -module-name main -swift-version 5 $DEFINES \
    -target "$1-apple-macos$MIN_OS" \
    -sdk "$SDK" \
    -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement \
    -framework ScreenCaptureKit -framework AVFoundation -framework AVKit -framework CoreMedia \
    "${ENGINE_FLAGS[@]+"${ENGINE_FLAGS[@]}"}" "${WEBP_FLAGS[@]}" \
    -o "$BUILD_DIR/$APP_NAME-$1" Sources/*.swift "${ENGINE_SOURCES[@]}"
}

trap 'trap - TERM; kill 0' INT
BINARIES=()
JOBS=()
for ARCH in "${ARCHS[@]}"; do
  echo "Compilando ($ARCH)..."
  compile "$ARCH" &
  JOBS+=("$!")
  BINARIES+=("$BUILD_DIR/$APP_NAME-$ARCH")
done
FAILED=0
for JOB in "${JOBS[@]}"; do
  wait "$JOB" || FAILED=1
done
[ "$FAILED" = "0" ] || exit 1

lipo -create "${BINARIES[@]}" -output "$APP/Contents/MacOS/$APP_NAME"
rm -f "${BINARIES[@]}"
cp "$APP/Contents/MacOS/$APP_NAME" "$BUILD_DIR/$APP_NAME.symbols"
strip -x "$APP/Contents/MacOS/$APP_NAME"

cp Info.plist "$APP/Contents/Info.plist"

if [ ! -f Resources/AppIcon.icns ]; then
  echo "Gerando ícone..."
  xcrun swift Tools/MakeIcon.swift "$PWD"
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
for LPROJ in Resources/*.lproj; do
  cp -R "$LPROJ" "$APP/Contents/Resources/"
done
cp -R Resources/Logos "$APP/Contents/Resources/Logos"
cp "$WEBP_DIR/LICENSE" "$APP/Contents/Resources/libwebp-LICENSE.txt"
printf "APPL????" > "$APP/Contents/PkgInfo"

echo "Assinando com $IDENTITY..."
codesign --force -s "$IDENTITY" "$APP"

if [ "${SKIP_INSTALL:-0}" = "1" ]; then
  echo "Pronto, sem instalar: $APP"
  exit 0
fi

echo "Instalando em /Applications..."
rm -rf "/Applications/$APP_NAME.app"
cp -R "$APP" "/Applications/$APP_NAME.app"

echo "Pronto: /Applications/$APP_NAME.app"
