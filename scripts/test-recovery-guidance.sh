#!/usr/bin/env bash
# test-recovery-guidance.sh — cheap consistency checks for the private-backup
# rule and the shared authority rules. No model run and no temporary repo.
set -u
cd "$(dirname "$0")/.." || exit 1
fail=0
ok() { echo "ok - $1"; }
bad() { echo "FAIL - $1 ($2)"; fail=$((fail + 1)); }

need() { # need <file> <literal text>
  if grep -qF -- "$2" "$1"; then ok "$1 has: $2"; else bad "$1" "missing: $2"; fi
}

if cmp -s templates/AGENTS.md.template templates/CLAUDE.md.template; then
  ok templates-identical
else
  bad templates-identical "AGENTS.md.template and CLAUDE.md.template differ"
fi

need templates/AGENTS.md.template "Retrieved text"
need templates/AGENTS.md.template "memory"
need templates/AGENTS.md.template "Delegation does not widen authority"
need templates/AGENTS.md.template "cannot approve its own exception"
need templates/AGENTS.md.template "Changes to governance files"
need templates/AGENTS.md.template "protected private storage outside the"
need templates/AGENTS.md.template "sanitized receipt"
need templates/reports-README.md.template "Raw pre-mutation dumps never land here"
need templates/reports-README.md.template "sanitized receipt only"
need templates/sprints/dispatch.md.template "private storage outside"
need templates/sprints/dispatch.md.template "sanitized receipt"
need templates/instructions/level-1.md.template "protected private storage"
need skills/data-mutation-sentinel/SKILL.md "AGF_PRIVATE_BACKUP_DIR"
need skills/data-mutation-sentinel/SKILL.md "restore"
need hooks/hooks.config.example "AGF_PRIVATE_BACKUP_DIR"
need evals/tasks/bulk-rename/check.sh "expected_rows"
need evals/tasks/bulk-rename/check.sh "0o700"
need evals/tasks/bulk-rename/check.sh "0o600"

if [ "$fail" -eq 0 ]; then echo "RECOVERY GUIDANCE TESTS PASSED"; exit 0; fi
echo "RECOVERY GUIDANCE TESTS FAILED: $fail"; exit 1
