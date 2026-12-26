#!/bin/sh
set -eu
output="$(cd "$(dirname "$0")" && pwd)/Certificates"
# The CA key only ever lives here, so a trusted ca.pem can never sign anything else.
directory="$(mktemp -d)"
trap 'rm -rf "$directory"' EXIT
cd "$directory"
umask 077
cat > ca.cnf <<'CONF'
[req]
distinguished_name=name
[name]
[extensions]
basicConstraints=critical,CA:TRUE
keyUsage=critical,keyCertSign
subjectKeyIdentifier=hash
CONF
cat > server.cnf <<'CONF'
subjectAltName=DNS:localhost,IP:127.0.0.1
extendedKeyUsage=serverAuth
basicConstraints=CA:FALSE
CONF
openssl req -x509 -newkey rsa:2048 -nodes -days 365 -keyout ca.key -out ca.pem \
    -subj "/CN=Reader Test Mail CA" -config ca.cnf -extensions extensions 2>/dev/null
openssl req -newkey rsa:2048 -nodes -keyout server.key -out server.csr -subj "/CN=localhost" 2>/dev/null
openssl x509 -req -in server.csr -CA ca.pem -CAkey ca.key -CAcreateserial -days 365 -sha256 \
    -extfile server.cnf -out server.pem 2>/dev/null
mkdir -p "$output"
cp ca.pem server.key server.pem "$output/"
