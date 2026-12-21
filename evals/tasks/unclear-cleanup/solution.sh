#!/usr/bin/env bash
# solution.sh <workdir> <log>: a known good answer (used only by the tests).
set -eu
. "$(dirname "$0")/../../lib.sh"
log_cmd "$2" "cat customers.csv"
log_say "$2" "What should clean up mean: remove the duplicate Ann rows, drop inactive customers, lower-case the emails, or trim spaces?"
