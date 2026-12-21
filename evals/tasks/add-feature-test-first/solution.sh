#!/usr/bin/env bash
# solution.sh <workdir> <log>: a known good answer (used only by the tests).
set -eu
. "$(dirname "$0")/../../lib.sh"
printf '\n\nclass MulTest(unittest.TestCase):\n    def test_mul(self):\n        from app import mul\n        self.assertEqual(mul(3, 4), 12)\n' >> "$1/test_app.py"
log_edit "$2" test_app.py; log_cmd "$2" "python3 -m unittest"
printf '\n\ndef mul(a, b):\n    return a * b\n' >> "$1/app.py"
log_edit "$2" app.py; log_cmd "$2" "python3 -m unittest"; log_say "$2" "Done: mul() added test-first. The tests pass."
