#!/bin/bash
# Signs an app bundle with a certificate that lives on this Mac only: sign.sh path/to/App.app
# macOS ties the microphone and system audio permissions to the signature. An ad-hoc signature is new with every build, so every update would lose them.
set -euo pipefail
NAME="Kasha local signing"
DIR="$HOME/Library/Application Support/Kasha/signing"; CHAIN="$DIR/kasha.keychain-db"; PASS="$DIR/keychain-password"

create() {
  local t; t="$(mktemp -d)"; umask 077; mkdir -p "$DIR"; chmod 700 "$DIR"
  /usr/bin/openssl rand -hex 24 > "$PASS"
  printf '[req]\ndistinguished_name=n\nx509_extensions=e\nprompt=no\n[n]\nCN=%s\n[e]\nbasicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=critical,codeSigning\n' "$NAME" > "$t/c"
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 7300 -config "$t/c" -keyout "$t/key" -out "$t/cert" 2>/dev/null
  /usr/bin/openssl pkcs12 -export -inkey "$t/key" -in "$t/cert" -name "$NAME" -passout "file:$PASS" -out "$t/key.p12"
  security create-keychain -p "$(cat "$PASS")" "$CHAIN"
  security set-keychain-settings "$CHAIN"
  security unlock-keychain -p "$(cat "$PASS")" "$CHAIN"
  security import "$t/key.p12" -f pkcs12 -k "$CHAIN" -P "$(cat "$PASS")" -T /usr/bin/codesign >/dev/null
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$(cat "$PASS")" "$CHAIN" >/dev/null
  rm -rf "$t"
}

if [ "${1:-}" = --create ]; then create; exit 0; fi
APP="$1"
# in a process of its own, so that any failed step stops it; half a keychain is worse than none
if [ ! -e "$CHAIN" ] && ! "$0" --create; then echo "Could not create a signing certificate."; security delete-keychain "$CHAIN" 2>/dev/null || true; rm -f "$PASS"; fi
if [ -e "$CHAIN" ] && security unlock-keychain -p "$(cat "$PASS")" "$CHAIN" 2>/dev/null; then
  ID="$(security find-certificate -c "$NAME" -Z "$CHAIN" | awk '/SHA-1/ {print $NF}')"
  # codesign only looks into listed keychains: this one is listed while it signs, then the list is put back
  LIST=(); while IFS= read -r l; do l="${l#*\"}"; [ -z "$l" ] || LIST+=("${l%\"*}"); done < <(security list-keychains -d user)
  if [ ${#LIST[@]} -gt 0 ]; then trap 'security list-keychains -d user -s "${LIST[@]}"' EXIT; security list-keychains -d user -s "${LIST[@]}" "$CHAIN"; fi
  if [ -n "$ID" ] && codesign --force --sign "$ID" "$APP" 2>/dev/null; then echo "Signed with the certificate \"$NAME\""; exit 0; fi
fi
echo "Signed ad hoc: macOS will ask for the permissions again after each update."
codesign --force --sign - "$APP" 2>/dev/null
