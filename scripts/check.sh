#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

source scripts/engine.sh
source scripts/webp.sh

SDK="$(xcrun --show-sdk-path --sdk macosx)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "Typechecking the app (arm64, macOS 13)..."
xcrun swiftc -typecheck -suppress-warnings -swift-version 5 -target arm64-apple-macos13.0 -sdk "$SDK" "${ENGINE_FLAGS[@]+"${ENGINE_FLAGS[@]}"}" "${WEBP_FLAGS[@]}" Sources/*.swift "${ENGINE_SOURCES[@]}"

if [ -z "$ENGINE_DIR" ]; then
  exit 0
fi

echo "Typechecking the demo build..."
xcrun swiftc -typecheck -suppress-warnings -swift-version 5 -D DEMO -target arm64-apple-macos13.0 -sdk "$SDK" "${ENGINE_FLAGS[@]+"${ENGINE_FLAGS[@]}"}" "${WEBP_FLAGS[@]}" Sources/*.swift "${ENGINE_SOURCES[@]}"

echo "Running recording checks..."
xcrun swiftc -swift-version 5 -parse-as-library -sdk "$SDK" -o "$WORK/recording-check" "${ENGINE_FLAGS[@]+"${ENGINE_FLAGS[@]}"}" "$ENGINE_DIR/swift/RecordingMotion.swift" "$ENGINE_DIR/swift/RecordingSensitive.swift" "$ENGINE_DIR/swift/RecordingTimelineSelection.swift" "$ENGINE_DIR/swift/RecordingTranscriptEdit.swift" Sources/FrameMargin.swift "$ENGINE_DIR/checks/RecordingCheck.swift"
"$WORK/recording-check"

echo "Running engine parity checks..."
"$ENGINE_DIR/checks/parity.sh"
