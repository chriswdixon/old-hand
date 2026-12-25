#!/bin/bash
# Makes a self-signed certificate for signing your own builds, so macOS keeps Old Hand's permissions when you rebuild.
# It is not trusted for anything else, and other Macs will not accept it. Delete it in Keychain Access any time.
set -euo pipefail
NAME="Old Hand Local Signing"
if security find-identity -p codesigning | grep -q "\"$NAME\""; then echo "\"$NAME\" is already in your keychain."; exit 0; fi
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
chmod 700 "$WORK"
cat > "$WORK/cert.conf" <<CONF
[req]
distinguished_name = name
x509_extensions = usage
prompt = no
[name]
CN = $NAME
[usage]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CONF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$WORK/cert.conf" -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
# The password only covers the moment between these two lines.
PASS="$(/usr/bin/openssl rand -hex 16)"
/usr/bin/openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" -out "$WORK/cert.p12" -passout "pass:$PASS"
security import "$WORK/cert.p12" -k "$(security login-keychain | tr -d ' "')" -P "$PASS" -T /usr/bin/codesign >/dev/null
echo "Added \"$NAME\" to your login keychain. If macOS asks to let codesign use it, choose Always Allow."
