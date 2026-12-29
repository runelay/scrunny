#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

source scripts/engine.sh
source scripts/webp.sh

SDK="$(xcrun --show-sdk-path --sdk macosx)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
trap 'trap - TERM; kill 0' INT

FILES=()
for FILE in Sources/*.swift; do
  [ "$FILE" = "Sources/main.swift" ] || FILES+=("$FILE")
done

typecheck() {
  xcrun swiftc -typecheck -whole-module-optimization -suppress-warnings -swift-version 5 "$@" -target arm64-apple-macos13.0 -sdk "$SDK" "${ENGINE_FLAGS[@]+"${ENGINE_FLAGS[@]}"}" "${WEBP_FLAGS[@]}" Sources/*.swift "${ENGINE_SOURCES[@]}"
}

projects_migration_checks() {
  xcrun swiftc -swift-version 5 -parse-as-library -sdk "$SDK" -o "$WORK/projects-migration-check" Sources/ProjectsMigration.swift Tools/ProjectsMigrationCheck.swift
  "$WORK/projects-migration-check"
}

library_disk_checks() {
  xcrun swiftc -Onone -j "$(sysctl -n hw.ncpu)" -suppress-warnings -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos13.0" -sdk "$SDK" -o "$WORK/library-disk-check" "${WEBP_FLAGS[@]}" "${FILES[@]}" Community/*.swift Tools/LibraryDiskCheck.swift
  mkdir -p "$WORK/disk-home"
  CFFIXED_USER_HOME="$WORK/disk-home" "$WORK/library-disk-check" "$WORK/disk-home"
}

recording_checks() {
  xcrun swiftc -swift-version 5 -parse-as-library -sdk "$SDK" -o "$WORK/recording-check" "${ENGINE_FLAGS[@]+"${ENGINE_FLAGS[@]}"}" "$ENGINE_DIR/swift/RecordingMotion.swift" "$ENGINE_DIR/swift/RecordingSensitive.swift" "$ENGINE_DIR/swift/RecordingTimelineSelection.swift" "$ENGINE_DIR/swift/RecordingTranscriptEdit.swift" Sources/FrameMargin.swift "$ENGINE_DIR/checks/RecordingCheck.swift"
  "$WORK/recording-check"
}

video_checks() {
  xcrun swiftc -Onone -j "$(sysctl -n hw.ncpu)" -suppress-warnings -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos13.0" -sdk "$SDK" -o "$WORK/video-check" "${ENGINE_FLAGS[@]}" "${WEBP_FLAGS[@]}" "${FILES[@]}" "${ENGINE_SOURCES[@]}" "$ENGINE_DIR/checks/VideoCheck.swift"
  mkdir -p "$WORK/home" "$WORK/video"
  CFFIXED_USER_HOME="$WORK/home" "$WORK/video-check" "$WORK/video"
}

TITLES=()
JOBS=()
start() {
  TITLES+=("$1")
  shift
  (set -e; "$@") > "$WORK/${#JOBS[@]}.log" 2>&1 &
  JOBS+=("$!")
}

start "Typechecking the app (arm64, macOS 13)..." typecheck
start "Checking the projects folder migration..." projects_migration_checks
start "Checking the library folders..." library_disk_checks
if [ -n "$ENGINE_DIR" ]; then
  start "Typechecking the demo build..." typecheck -D DEMO
  start "Running recording checks..." recording_checks
  start "Running engine parity checks..." "$ENGINE_DIR/checks/parity.sh"
  start "Exporting and checking test videos..." video_checks
fi

FAILED=0
for INDEX in "${!JOBS[@]}"; do
  echo "${TITLES[$INDEX]}"
  STATUS=0
  wait "${JOBS[$INDEX]}" || STATUS=$?
  cat "$WORK/$INDEX.log"
  if [ "$STATUS" != "0" ]; then
    echo "Failed (exit $STATUS)" >&2
    FAILED=1
  fi
done
exit "$FAILED"
