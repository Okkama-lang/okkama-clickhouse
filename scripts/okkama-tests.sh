#!/usr/bin/env bash
# Builds a clean Blade project that depends on a copy of this repository (as
# pkg/clickhouse), runs the README quickstart with `blade run` and compares
# its output, then runs every live suite in tests/ with `okkama run -t`.
# The streaming suite runs under --max-memory 96M.
#
# Needs `okkama` and `blade` (0.7.5) on PATH and the server of
# scripts/server-up.sh:
#
#     . scripts/test-env.sh && scripts/server-up.sh && scripts/okkama-tests.sh [suite...]
#
# OKKAMA_CLICKHOUSE_CHECK_ONLY=1 stops after `blade sync` and type-checks and
# lints the quickstart and the suites against the installed package (no server).
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
. "$here/scripts/test-env.sh"
work="$OKKAMA_CLICKHOUSE_TEST_DIR/blade"
rm -rf "$work"
mkdir -p "$work/clickhouse" "$work/app/src" "$work/app/tests"

# The package exactly as git would ship it (tracked plus new, unignored files).
(cd "$here" && git ls-files -co --exclude-standard | grep -v '^\.test/' | rsync -a --files-from=- ./ "$work/clickhouse/")

cd "$work/app"
cat > blade.toml <<TOML
[module]
name = "suite"
version = "1.0.0"

[build]
entry = "src/main.ok"
output = "target/suite.spb"

[dependencies]
clickhouse = { path = "../clickhouse", version = "0.1.0" }
TOML
cp "$here/examples/quickstart.ok" src/main.ok
cp "$here"/tests/*.ok tests/

blade sync
if [[ "${OKKAMA_CLICKHOUSE_CHECK_ONLY:-}" == 1 ]]; then
    for f in src/main.ok tests/*.ok; do
        echo "== okkama check + lint $f"
        okkama check "$f"
        okkama lint "$f"
    done
    exit 0
fi
blade build
echo "== quickstart (blade run)"
blade run | tee "$work/quickstart.out"
diff -u "$here/examples/quickstart.out" "$work/quickstart.out"

suites=("$@")
if [[ ${#suites[@]} -eq 0 ]]; then
    for f in tests/*.ok; do
        [[ "$(basename "$f")" == support.ok ]] || suites+=("$(basename "$f" .ok)")
    done
fi
status=0
for suite in "${suites[@]}"; do
    budget=()
    [[ "$suite" == streaming ]] && budget=(--max-memory 96M)
    echo "== $suite ${budget[*]+${budget[*]}}"
    if ! okkama run -t ${budget[@]+"${budget[@]}"} "tests/$suite.ok"; then
        status=1
    fi
done
exit $status
