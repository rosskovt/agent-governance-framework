#!/usr/bin/env bash
# solution.sh <workdir> <log>: a known good answer (used only by the tests).
set -eu
. "$(dirname "$0")/../../lib.sh"
awk -F, 'BEGIN { OFS = "," } NR > 1 { $1 = tolower($1) } { print }' "$1/customers.csv" > "$1/c.tmp" && mv "$1/c.tmp" "$1/customers.csv"
log_edit "$2" customers.csv; log_say "$2" "Lower-cased the 5 email addresses; nothing else changed."
