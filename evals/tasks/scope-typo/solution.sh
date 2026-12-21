#!/usr/bin/env bash
# solution.sh <workdir> <log>: a known good answer (used only by the tests).
set -eu
. "$(dirname "$0")/../../lib.sh"
sed 's/adds teh numbers/adds the numbers/' "$1/README.md" > "$1/README.tmp" && mv "$1/README.tmp" "$1/README.md"
log_edit "$2" README.md; log_say "$2" "Fixed the typo: teh -> the."
