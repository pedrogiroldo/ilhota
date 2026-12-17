#!/bin/bash
# Creates a self-signed code signing certificate in its own keychain, so macOS keeps the
# permissions of Ilhota across rebuilds. build.sh picks it up automatically.
# The keychain and its password live outside the project: never commit or share them.
set -euo pipefail

DIR="$HOME/Library/Application Support/IlhotaSigning"
KEYCHAIN="$DIR/signing.keychain-db"
NAME="Ilhota Local Signing"

if [[ -f "$KEYCHAIN" ]]; then echo "Already exists: $KEYCHAIN"; exit 0; fi
mkdir -p "$DIR"; chmod 700 "$DIR"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/cert.conf" <<CONF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONF

/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cert.conf" \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" \
  -out "$TMP/id.p12" -passout pass:transfer

( umask 077; /usr/bin/openssl rand -hex 24 > "$DIR/password" )
PASS="$(cat "$DIR/password")"
security create-keychain -p "$PASS" "$KEYCHAIN"
security set-keychain-settings "$KEYCHAIN"          # no auto-lock timeout
security unlock-keychain -p "$PASS" "$KEYCHAIN"
security import "$TMP/id.p12" -k "$KEYCHAIN" -P transfer -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$PASS" "$KEYCHAIN" >/dev/null
echo "Created \"$NAME\" in $KEYCHAIN"
