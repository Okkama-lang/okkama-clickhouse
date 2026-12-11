#!/usr/bin/env bash
# Starts the ClickHouse test container: HTTP on 127.0.0.1:$..._HTTP_PORT,
# HTTPS (test CA, DNS:localhost) on 127.0.0.1:$..._HTTPS_PORT, user
# $OKKAMA_CLICKHOUSE_USER with a password. Idempotent.
set -euo pipefail
. "$(dirname "$0")/test-env.sh"
"$(dirname "$0")/test-certs.sh" >/dev/null
container="$OKKAMA_CLICKHOUSE_TEST_CONTAINER"
if [[ "$(docker inspect -f '{{.State.Running}}' "$container" 2>/dev/null || true)" == true ]]; then
    echo "$container already running"
    exit 0
fi
docker rm -f "$container" >/dev/null 2>&1 || true
config="$OKKAMA_CLICKHOUSE_TEST_DIR/config.d"
mkdir -p "$config"
cat > "$config/tls.xml" <<'XML'
<clickhouse>
    <https_port>8443</https_port>
    <openSSL>
        <server>
            <certificateFile>/certs/server.pem</certificateFile>
            <privateKeyFile>/certs/server.key</privateKeyFile>
            <verificationMode>none</verificationMode>
            <loadDefaultCAFile>false</loadDefaultCAFile>
            <disableProtocols>sslv2,sslv3,tlsv1,tlsv1_1</disableProtocols>
        </server>
    </openSSL>
</clickhouse>
XML
chmod 644 "$config/tls.xml"
docker run -d --name "$container" \
    -p "127.0.0.1:$OKKAMA_CLICKHOUSE_TEST_HTTP_PORT:8123" \
    -p "127.0.0.1:$OKKAMA_CLICKHOUSE_TEST_HTTPS_PORT:8443" \
    -v "$OKKAMA_CLICKHOUSE_TEST_CERTS:/certs:ro" \
    -v "$config/tls.xml:/etc/clickhouse-server/config.d/tls.xml:ro" \
    -e CLICKHOUSE_USER="$OKKAMA_CLICKHOUSE_USER" \
    -e CLICKHOUSE_PASSWORD="$OKKAMA_CLICKHOUSE_PASSWORD" \
    -e CLICKHOUSE_DEFAULT_ACCESS_MANAGEMENT=1 \
    --ulimit nofile=262144:262144 \
    --memory 2g --cpus 2 \
    "$OKKAMA_CLICKHOUSE_TEST_IMAGE" >/dev/null
for _ in $(seq 1 100); do
    if curl -fsS "http://127.0.0.1:$OKKAMA_CLICKHOUSE_TEST_HTTP_PORT/ping" 2>/dev/null | grep -q Ok; then
        break
    fi
    sleep 0.3
done
curl -fsS "http://127.0.0.1:$OKKAMA_CLICKHOUSE_TEST_HTTP_PORT/ping" | grep -q Ok
curl -fsS --cacert "$OKKAMA_CLICKHOUSE_CA" "https://localhost:$OKKAMA_CLICKHOUSE_TEST_HTTPS_PORT/ping" | grep -q Ok
echo "$container: $OKKAMA_CLICKHOUSE_TEST_IMAGE on $OKKAMA_CLICKHOUSE_URL and $OKKAMA_CLICKHOUSE_TLS_URL"
