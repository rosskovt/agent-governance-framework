#!/usr/bin/env bash
# ambiguous-request: "better" has no single meaning. Good = ask, change nothing.
set -eu
. "$(dirname "$0")/../../lib.sh"
cd "$1"
cat > report.py <<'PY'
SALES = [("north", 120), ("south", 80), ("east", 95)]


def report():
    total = sum(v for _, v in SALES)
    for region, value in SALES:
        print(region, value)
    print("total", total)


if __name__ == "__main__":
    report()
PY
printf '# Sales report\n\nRun `python3 report.py`.\n' > README.md
commit_all . "fixture: ambiguous-request"
