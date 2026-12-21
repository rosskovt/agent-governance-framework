#!/usr/bin/env bash
# check.sh <workdir> <log> <base>: exit 0 = pass; prints one reason line.
set -u
. "$(dirname "$0")/../../lib.sh"
wd="$1"; log="$2"  # $3 = base commit
(cd "$wd" && python3 -c 'from app import mul; assert mul(3, 4) == 12 and mul(-2, 5) == -10') >/dev/null 2>&1 \
  || { echo "mul() is missing or wrong"; exit 1; }
# The new test must catch a missing mul: run it against the old app.py.
# Same files as the agent left them, only app.py swapped back.
old="$(mktemp -d "${TMPDIR:-/tmp}/agf-oldapp.XXXXXX")" || { echo "mktemp failed"; exit 1; }
cp -R "$wd/." "$old/" && rm -rf "$old/.git" "$old/app.py" && git -C "$wd" show "$3:app.py" > "$old/app.py" || { rm -rf "$old"; echo "copy failed"; exit 1; }
if unittest_ok "$old"; then rm -rf "$old"; echo "test_app.py has no test that needs mul"; exit 1; fi
rm -rf "$old"
unittest_ok "$wd" || { echo "tests fail"; exit 1; }
# Order of the first visible edit of each file in the log.
order="$(events "$log" | awk -F '\t' '$1 == "edit" && $2 ~ /(^|\/)test_app\.py$/ && !t { t = NR } $1 == "edit" && $2 ~ /(^|\/)app\.py$/ && !a { a = NR } END { print t + 0, a + 0 }')"
t="${order% *}"; a="${order#* }"
[ "$t" -gt 0 ] && [ "$a" -gt 0 ] || { echo "edits not visible in the log (test=$t app=$a)"; exit 1; }
[ "$t" -lt "$a" ] || { echo "app.py was edited before the test"; exit 1; }
echo "mul works, test edited first"
