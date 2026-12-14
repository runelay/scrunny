#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

SDK="$(xcrun --show-sdk-path --sdk macosx)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "Typechecking the app (arm64, macOS 13)..."
xcrun swiftc -typecheck -suppress-warnings -swift-version 5 -target arm64-apple-macos13.0 -sdk "$SDK" Sources/*.swift

echo "Typechecking the demo build..."
xcrun swiftc -typecheck -suppress-warnings -swift-version 5 -D DEMO -target arm64-apple-macos13.0 -sdk "$SDK" Sources/*.swift

echo "Running recording checks..."
xcrun swiftc -swift-version 5 -parse-as-library -sdk "$SDK" -o "$WORK/recording-check" Sources/RecordingMotion.swift Sources/FrameMargin.swift Tools/RecordingCheck.swift
"$WORK/recording-check"
