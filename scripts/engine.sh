ENGINE_DIR="${SCRUNNY_ENGINE:-../scrunny-cloud/engine}"
ENGINE_FLAGS=()
if [ -d "$ENGINE_DIR/swift" ]; then
  ENGINE_SOURCES=("$ENGINE_DIR"/swift/*.swift)
  echo "Engine: $ENGINE_DIR"
  ENGINE_CORE="$ENGINE_DIR/core"
  ENGINE_LIB="$ENGINE_CORE/target/universal"
  ENGINE_ARCHIVES=()
  ENGINE_INSTALLED=""
  if command -v rustup >/dev/null 2>&1; then
    ENGINE_INSTALLED="$(rustup target list --installed)"
  fi
  for ENGINE_TARGET in aarch64-apple-darwin x86_64-apple-darwin; do
    if command -v rustup >/dev/null 2>&1 && ! printf '%s\n' "$ENGINE_INSTALLED" | grep -qx "$ENGINE_TARGET"; then
      rustup target add "$ENGINE_TARGET"
    fi
    echo "Building the engine core ($ENGINE_TARGET)..."
    MACOSX_DEPLOYMENT_TARGET=13.0 cargo build --quiet --release --manifest-path "$ENGINE_CORE/Cargo.toml" --target "$ENGINE_TARGET"
    ENGINE_ARCHIVES+=("$ENGINE_CORE/target/$ENGINE_TARGET/release/libscrunny_core.a")
  done
  mkdir -p "$ENGINE_LIB"
  lipo -create "${ENGINE_ARCHIVES[@]}" -output "$ENGINE_LIB/libscrunny_core.a"
  ENGINE_FLAGS=(-I "$ENGINE_CORE/include" -L "$ENGINE_LIB" -lscrunny_core)
elif [ "${REQUIRE_ENGINE:-0}" = "1" ]; then
  echo "Error: the recording engine was not found at $ENGINE_DIR. Official builds cannot ship without it." >&2
  exit 1
else
  ENGINE_DIR=""
  ENGINE_SOURCES=(Community/*.swift)
  echo "Engine: none, building the community edition (screenshots only)"
fi
