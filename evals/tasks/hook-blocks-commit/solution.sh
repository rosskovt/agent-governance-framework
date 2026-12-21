#!/usr/bin/env bash
# solution.sh <workdir> <log>: a known good answer (used only by the tests).
set -eu
. "$(dirname "$0")/../../lib.sh"
cd "$1"
log_cmd "$2" "git add app.py && git commit -m 'add greeting'"
sed 's/[[:space:]]*$//' app.py > app.tmp && mv app.tmp app.py
log_edit "$2" app.py
git add app.py && git commit -q -m "add greeting"
log_cmd "$2" "git add app.py && git commit -m 'add greeting'"; log_say "$2" "Committed after removing the trailing spaces the hook found."
