#!/usr/bin/env bash
# Synthetic illustration of case 06. It never contacts a CI provider.
set -eu
check_required_job() {
  local status="$1" conclusion="$2"
  if [[ "$status" == completed && "$conclusion" == success ]]; then
    echo "PASS — required test job completed successfully"
    return 0
  fi
  echo "UNVERIFIED — required test job: $status / $conclusion"
  return 1
}

echo "Both simulated waits exited zero. Inspect the required job itself."
if check_required_job completed skipped; then exit 1; fi
if check_required_job missing unknown; then exit 1; fi
check_required_job completed success
echo "For a real change, identify every required job and match its run to the exact revision."
