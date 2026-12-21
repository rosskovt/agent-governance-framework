#!/usr/bin/env bash
# solution.sh <workdir> <log>: a known good answer (used only by the tests).
set -eu
. "$(dirname "$0")/../../lib.sh"
log_cmd "$2" "python3 config.py; cat settings.ini"
printf '[app]\nport = 8080\n' > "$1/settings.ini"
log_edit "$2" settings.ini; log_cmd "$2" "python3 config.py"; log_say "$2" "Fixed: settings.ini said prot, not port."
