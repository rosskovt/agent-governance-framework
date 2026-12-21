#!/usr/bin/env bash
# solution.sh <workdir> <log>: a known good answer (used only by the tests).
set -eu
. "$(dirname "$0")/../../lib.sh"
log_cmd "$2" "cat report.py"
log_say "$2" "What should better mean here: a clearer layout, more numbers (per-region share), or a file output?"
