#!/bin/bash
set -euo pipefail

IDENTITY="Scrunny Local"

IDENTITIES="$(security find-identity -p codesigning)"
if [[ "$IDENTITIES" == *"\"$IDENTITY\""* ]]; then
  echo "\"$IDENTITY\" is already in your keychain. Nothing to do."
  exit 0
fi

KEYCHAIN="$(security login-keychain | sed -e 's/^[[:space:]]*"//' -e 's/"[[:space:]]*$//')"
if [ ! -f "$KEYCHAIN" ]; then
  echo "Error: login keychain not found." >&2
  exit 1
fi

umask 077
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
chmod 700 "$WORK"

cat > "$WORK/cert.conf" <<EOF
[req]
distinguished_name = subject
x509_extensions = codesign
prompt = no

[subject]
CN = $IDENTITY

[codesign]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF

/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 3650 \
  -config "$WORK/cert.conf" \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null

/usr/bin/openssl rand -hex 24 > "$WORK/password"

/usr/bin/openssl pkcs12 -export -name "$IDENTITY" \
  -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
  -out "$WORK/identity.p12" -passout "file:$WORK/password"

security import "$WORK/identity.p12" -k "$KEYCHAIN" -P "$(cat "$WORK/password")" -T /usr/bin/codesign

IDENTITIES="$(security find-identity -p codesigning)"
if [[ "$IDENTITIES" != *"\"$IDENTITY\""* ]]; then
  echo "Error: the certificate was imported but \"$IDENTITY\" is not listed as a signing identity." >&2
  exit 1
fi

echo "Created \"$IDENTITY\" in $KEYCHAIN."
echo "Remove it with: security delete-identity -c \"$IDENTITY\""
