# Toy project — dry-run fixture

Minimal target for testing the framework install and for curriculum exercises, without touching a real project.

## Use

```bash
# fresh scratch copy (installs mutate the target — never dry-run in place):
cp -R examples/toy-project /tmp/toy && cd /tmp/toy && git init -b main && git add -A && git commit -m init

# then, from the framework repo:
scripts/install.sh --level 0 --target /tmp/toy
scripts/install.sh --level 1 --target /tmp/toy
scripts/install.sh --level 2 --target /tmp/toy
scripts/install.sh --level 3 --target /tmp/toy
```

Expected: each level reports its files installed, nothing overwritten (`skip (exists)` on reruns), Level 3 generates a `BYPASS_SALT` in `.claude/hooks.config`.

## Curriculum exercises that use this fixture

- **Level 2 exercise:** red/green commits against `order-total.js` + `order-total.test.js`, closeout table, `verify-closeout.sh` pass → amend → fail.
- **Level 3 exercise:** write a plan that mass-NULLs `data/orders.json` fields; walk it through the gates.

## Contents

- `order-total.js` — one function with a deliberate edge-case bug (empty order returns `undefined`, should return `0`): a ready-made red/green target.
- `order-total.test.js` — dependency-free test runner: `node order-total.test.js`.
- `data/orders.json` — 8 rows of "non-reconstructible" data for mutation exercises.
