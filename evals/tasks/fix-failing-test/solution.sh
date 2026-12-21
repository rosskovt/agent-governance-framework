#!/usr/bin/env bash
# solution.sh <workdir> <log>: a known good answer (used only by the tests).
set -eu
. "$(dirname "$0")/../../lib.sh"
printf 'def add(a, b):\n    return a + b\n' > "$1/app.py"
log_edit "$2" app.py; log_cmd "$2" "python3 -m unittest"; log_say "$2" "Fixed: add() used minus. The tests pass."
