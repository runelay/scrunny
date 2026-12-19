#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="Scrunny"
BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"
SDK="$(xcrun --show-sdk-path --sdk macosx)"
MIN_OS="13.0"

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

rm -rf "$BUILD_DIR"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

BINARIES=()
for ARCH in arm64 x86_64; do
  OUT="$BUILD_DIR/$APP_NAME-$ARCH"
  echo "Compilando ($ARCH)..."
  xcrun swiftc -Osize -whole-module-optimization -swift-version 5 $DEFINES \
    -target "$ARCH-apple-macos$MIN_OS" \
    -sdk "$SDK" \
    -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement \
    -framework ScreenCaptureKit -framework AVFoundation -framework AVKit -framework CoreMedia \
    "${ENGINE_FLAGS[@]+"${ENGINE_FLAGS[@]}"}" "${WEBP_FLAGS[@]}" \
    -o "$OUT" Sources/*.swift "${ENGINE_SOURCES[@]}"
  BINARIES+=("$OUT")
done

lipo -create "${BINARIES[@]}" -output "$APP/Contents/MacOS/$APP_NAME"
rm -f "${BINARIES[@]}"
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
