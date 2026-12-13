#!/usr/bin/env bash
# The README's quickstart must be examples/quickstart.ok, and the output it
# shows examples/quickstart.out, byte for byte: the code and output the README
# shows are the ones the test run executes and compares.
set -euo pipefail
cd "$(dirname "$0")/.."
python3 - <<'PY'
import re, sys
readme = open("README.md", encoding="utf-8").read()
for name, fence, path in (("quickstart", r"(?:okkama|typescript)", "examples/quickstart.ok"),
                          ("quickstart-output", "text", "examples/quickstart.out")):
    m = re.search(r"<!-- %s:begin -->\n```%s\n(.*?)```\n<!-- %s:end -->" % (name, fence, name), readme, re.S)
    if not m:
        sys.exit("README.md has no %s block between the markers" % name)
    if m.group(1) != open(path, encoding="utf-8").read():
        sys.exit("README.md %s differs from %s" % (name, path))
print("README quickstart and its output match examples/")
PY
