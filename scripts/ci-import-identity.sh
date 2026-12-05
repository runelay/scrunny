#!/bin/bash
set -euo pipefail

: "${IDENTITY:?IDENTITY is required}"
: "${IDENTITY_SHA1:?IDENTITY_SHA1 is required}"
: "${RUNNER_TEMP:?RUNNER_TEMP is required}"

if [ -z "${SIGNING_P12_BASE64:-}" ] || [ -z "${SIGNING_P12_PASSWORD:-}" ]; then
  echo "::error::Set the SIGNING_P12_BASE64 and SIGNING_P12_PASSWORD repository secrets."
  exit 1
fi

KEYCHAIN="$RUNNER_TEMP/signing.keychain-db"
KEYCHAIN_PASSWORD="$(openssl rand -hex 24)"
P12="$RUNNER_TEMP/identity.p12"
trap 'rm -f "$P12"' EXIT

security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
security set-keychain-settings -lut 3600 "$KEYCHAIN"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
printf '%s' "$SIGNING_P12_BASE64" | base64 --decode > "$P12"
security import "$P12" -k "$KEYCHAIN" -P "$SIGNING_P12_PASSWORD" -T /usr/bin/codesign
security set-key-partition-list -S apple-tool:,apple: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" > /dev/null

EXISTING=()
while IFS= read -r LINE; do
  LINE="${LINE#"${LINE%%[![:space:]]*}"}"
  LINE="${LINE#\"}"
  EXISTING+=("${LINE%\"}")
done < <(security list-keychains -d user)
security list-keychains -d user -s "$KEYCHAIN" "${EXISTING[@]}"

if ! security find-identity -p codesigning "$KEYCHAIN" | grep -F "$IDENTITY_SHA1" | grep -qF "\"$IDENTITY\""; then
  echo "::error::The imported certificate is not \"$IDENTITY\" ($IDENTITY_SHA1). Installed copies would refuse the update."
  exit 1
fi
echo "Imported \"$IDENTITY\"."
