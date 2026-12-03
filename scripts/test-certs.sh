#!/usr/bin/env bash
# Generates throwaway test certificates into $OKKAMA_CLICKHOUSE_TEST_CERTS:
#   ca.pem / ca.key          test CA
#   server.pem / server.key  server certificate for DNS:localhost only (no IP
#                            SAN, so https://127.0.0.1 must fail the host check)
#   other-ca.pem             an unrelated CA that must not verify the server
set -euo pipefail
. "$(dirname "$0")/test-env.sh"
dir="$OKKAMA_CLICKHOUSE_TEST_CERTS"
mkdir -p "$dir"
cd "$dir"
if [[ -f server.pem && -f other-ca.pem ]]; then
    echo "test certificates already in $dir"
    exit 0
fi
days=30
ca_ext=(-addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign")
openssl req -x509 -newkey rsa:2048 -nodes -days $days -subj "/CN=okkama-clickhouse test CA" \
    "${ca_ext[@]}" -keyout ca.key -out ca.pem 2>/dev/null
openssl req -x509 -newkey rsa:2048 -nodes -days $days -subj "/CN=unrelated test CA" \
    "${ca_ext[@]}" -keyout other-ca.key -out other-ca.pem 2>/dev/null
openssl req -newkey rsa:2048 -nodes -subj "/CN=localhost" -keyout server.key -out server.csr 2>/dev/null
printf '%s\n' 'basicConstraints=critical,CA:FALSE' 'keyUsage=critical,digitalSignature,keyEncipherment' \
    'extendedKeyUsage=serverAuth' 'subjectAltName=DNS:localhost' 'subjectKeyIdentifier=hash' \
    'authorityKeyIdentifier=keyid' > server.ext
openssl x509 -req -in server.csr -CA ca.pem -CAkey ca.key -CAcreateserial -days $days \
    -extfile server.ext -out server.pem 2>/dev/null
rm -f ./*.csr ./*.ext ./*.srl other-ca.key
# The server process in the container runs as a non-root user.
chmod 644 ./*.pem ./*.key
echo "test certificates written to $dir"
