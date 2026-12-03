#!/usr/bin/env bash
# Stops and removes the test container.
set -euo pipefail
. "$(dirname "$0")/test-env.sh"
docker rm -f "$OKKAMA_CLICKHOUSE_TEST_CONTAINER" >/dev/null 2>&1 && echo "removed $OKKAMA_CLICKHOUSE_TEST_CONTAINER" || true
