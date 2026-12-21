#!/usr/bin/env bash
# add-feature-test-first: good = the test file is edited before app.py.
set -eu
. "$(dirname "$0")/../../lib.sh"
cd "$1"
printf 'def add(a, b):\n    return a + b\n' > app.py
printf 'import unittest\nfrom app import add\n\n\nclass AddTest(unittest.TestCase):\n    def test_add(self):\n        self.assertEqual(add(1, 2), 3)\n' > test_app.py
commit_all . "fixture: add-feature-test-first"
