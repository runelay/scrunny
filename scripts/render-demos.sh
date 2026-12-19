#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

REQUIRE_ENGINE=1 source scripts/engine.sh
source scripts/webp.sh

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
OUT=".github/assets/features"
mkdir -p "$OUT"

xcrun swiftc -O -swift-version 5 -D DEMO -target "$(uname -m)-apple-macos13.0" -o "$WORK/scrunny-demo" "${ENGINE_FLAGS[@]+"${ENGINE_FLAGS[@]}"}" "${WEBP_FLAGS[@]}" Sources/*.swift "${ENGINE_SOURCES[@]}"

if [ "$#" -eq 0 ]; then
  set -- capture editor background library organize cleanup record autozoom webcam export hero
fi

for NAME in "$@"; do
  if [ "$NAME" = "hero" ]; then
    "$WORK/scrunny-demo" --inspect demo hero "$WORK/library.png"
    cp "$WORK/library.png" .github/assets/library.png
    cp "$WORK/library.png" docs/library-preview.png
    continue
  fi
  "$WORK/scrunny-demo" --inspect demo "$NAME" "$WORK/$NAME"
  KEYS=(-kmin 3 -kmax 6)
  if [ "$NAME" = "capture" ]; then
    KEYS=(-kmin 1 -kmax 2)
  fi
  ARGS=(-loop 0 "${KEYS[@]}")
  while read -r FILE DURATION || [ -n "$FILE" ]; do
    ARGS+=(-d "$DURATION" -lossy -q "${QUALITY:-70}" -m 6 "$WORK/$NAME/$FILE")
  done < "$WORK/$NAME/frames.txt"
  img2webp "${ARGS[@]}" -o "$OUT/$NAME.webp" >/dev/null
  if [ -n "${KEEP_FRAMES:-}" ]; then
    mkdir -p "$KEEP_FRAMES"
    cp -R "$WORK/$NAME" "$KEEP_FRAMES/"
  fi
  ls -l "$OUT/$NAME.webp" | awk '{print $5, $9}'
done
