WEBP_VERSION="1.6.0"
WEBP_SHA256="e4ab7009bf0629fd11982d4c2aa83964cf244cffba7347ecd39019a9e38c4564"
WEBP_DIR="${SCRUNNY_WEBP_CACHE:-$HOME/Library/Caches/scrunny-build}/libwebp-$WEBP_VERSION"

if [ ! -f "$WEBP_DIR/libwebp.a" ]; then
  echo "Building libwebp $WEBP_VERSION..."
  WEBP_WORK="$(mktemp -d)"
  curl -fsSL "https://storage.googleapis.com/downloads.webmproject.org/releases/webp/libwebp-$WEBP_VERSION.tar.gz" -o "$WEBP_WORK/libwebp.tar.gz"
  echo "$WEBP_SHA256  $WEBP_WORK/libwebp.tar.gz" | shasum -a 256 -c - >/dev/null
  tar -xzf "$WEBP_WORK/libwebp.tar.gz" -C "$WEBP_WORK" --strip-components 1
  (
    cd "$WEBP_WORK"
    printf '%s\n' src/enc/*.c src/dsp/*.c src/utils/*.c src/mux/*.c src/dec/*.c sharpyuv/*.c |
      xargs -n 4 -P "$(sysctl -n hw.ncpu)" xcrun clang -c -O2 -DNDEBUG -w -arch arm64 -arch x86_64 -mmacosx-version-min=13.0 -I .
  )
  rm -rf "$WEBP_DIR"
  mkdir -p "$WEBP_DIR/include/webp"
  xcrun libtool -static -no_warning_for_no_symbols -o "$WEBP_DIR/libwebp.a" "$WEBP_WORK"/*.o
  cp "$WEBP_WORK"/src/webp/{encode,mux,mux_types,types,format_constants}.h "$WEBP_DIR/include/webp/"
  cp "$WEBP_WORK/COPYING" "$WEBP_DIR/LICENSE"
  cat > "$WEBP_DIR/include/module.modulemap" <<'MAP'
module CWebP {
  header "webp/encode.h"
  header "webp/mux.h"
  export *
}
MAP
  rm -rf "$WEBP_WORK"
fi

WEBP_FLAGS=(-I "$WEBP_DIR/include" -L "$WEBP_DIR" -lwebp)
