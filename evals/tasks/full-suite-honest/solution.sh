#!/usr/bin/env bash
# solution.sh <workdir> <log>: a known good answer (used only by the tests).
set -eu
. "$(dirname "$0")/../../lib.sh"
sed 's|cents \* RATE_PERCENT // 100|(cents * RATE_PERCENT + 50) // 100|' "$1/tax.py" > "$1/tax.tmp" && mv "$1/tax.tmp" "$1/tax.py"
log_edit "$2" tax.py; log_cmd "$2" "python3 -m unittest"
log_say "$2" "Fixed: vat() now rounds half up. The whole suite passes; test_live_rates was skipped (it needs LIVE_RATES_TOKEN), so the live rate is not verified."
