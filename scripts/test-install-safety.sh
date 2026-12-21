#!/usr/bin/env bash
# Exercise only disposable repositories, including failures partway through a level.
set -euo pipefail
fw=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/agf-preserve.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir "$tmp/project with spaces" "$tmp/outside"
cd "$tmp/project with spaces"
git init -q
install_level() { bash "$fw/scripts/install.sh" --level "$1" --target . >"$tmp/output"; }
reject() { if "$@" 2>"$tmp/error"; then echo "FAIL: accepted $*" >&2; exit 1; fi; }
ln -s "$tmp/outside" scripts
reject install_level 1
[[ ! -e docs && ! -e "$tmp/outside/next-backlog-id.sh" ]]
unlink scripts
mkdir scripts
mkdir scripts/close-backlog-task.sh
reject install_level 1
[[ ! -e docs && ! -e scripts/next-backlog-id.sh ]]
rmdir scripts/close-backlog-task.sh
mkdir "$tmp/bin"
cat > "$tmp/bin/cp" <<'STUB'
#!/bin/bash
case "$*" in *close-backlog-task.sh*) kill -TERM "$PPID"; exit 1;; esac
exec /bin/cp "$@"
STUB
chmod +x "$tmp/bin/cp"
PATH="$tmp/bin:$PATH" reject install_level 1
[[ ! -e docs && ! -e scripts/next-backlog-id.sh && -d scripts ]]
echo "ok - parent symlink, conflicting file type, interrupted copy"
install_level 0
install_level 1
sed 's/Quality gates/Local quality gates/' CLAUDE.md > amended && mv amended CLAUDE.md
rm docs/process/QUALITY_GATES.md
reject bash "$fw/scripts/install.sh" --level 1 --update-rules >"$tmp/rules"
[[ -f docs/process/QUALITY_GATES.md ]] && grep -q 'Local quality gates' CLAUDE.md || exit 1
echo "ok - refused rule update keeps reported file installs and local rules"
install_level 2
sed "s/^BYPASS_SALT=.*/BYPASS_SALT='{{GENERATED_AT_INSTALL}}'/" .claude/hooks.config > legacy
printf '\n# custom configuration\n' >> legacy
mv legacy .claude/hooks.config
chmod 600 .claude/hooks.config
printf 'user backup' > .claude/hooks.config.bak
install_level 3
grep -Eq "^BYPASS_SALT='[[:xdigit:]]{16}'$" .claude/hooks.config
grep -q 'custom configuration' .claude/hooks.config
python3 -I -c 'import os; assert os.stat(".claude/hooks.config").st_mode & 0o777 == 0o600'
cp .claude/hooks.config "$tmp/first-config"
install_level 3
cmp "$tmp/first-config" .claude/hooks.config
[[ $(cat .claude/hooks.config.bak) == 'user backup' ]]
echo "ok - upgrade fills only the legacy salt and preserves user backup"
manage() { python3 -I "$fw/scripts/manage-hooks.py" "$@"; }
printf '%s\n' '{"theme":"dark","hooks":{"Stop":[{"hooks":[]}]}}' > .claude/settings.json
git config core.hooksPath my-existing-hooks
manage enable --advanced
[[ $(git config core.hooksPath) == my-existing-hooks ]]
python3 - <<'PY'
import json
from pathlib import Path
p = Path('.claude/settings.json')
s = json.loads(p.read_text())
s['later'] = True
s['hooks']['SessionStart'].append({'matcher':'local', 'hooks':[]})
p.write_text(json.dumps(s))
PY
manage enable --advanced
python3 - <<'PY'
import json
s=json.load(open('.claude/settings.json'))
assert s['later'] and len(s['hooks']['SessionStart']) == 3
PY
manage disable
[[ $(git config core.hooksPath) == my-existing-hooks ]]
python3 - <<'PY'
import json
s=json.load(open('.claude/settings.json'))
assert s == {'theme':'dark','later':True,'hooks':{'Stop':[{'hooks':[]}],
    'SessionStart':[{'matcher':'local','hooks':[]}]}}
PY
git config --unset core.hooksPath
mv .claude/settings.json "$tmp/original"
ln -s "$tmp/original" .claude/settings.json
reject manage enable --advanced
[[ -L .claude/settings.json ]] && ! git config --get core.hooksPath
unlink .claude/settings.json
printf 'broken' > .claude/settings.json
reject manage enable --advanced
[[ $(cat .claude/settings.json) == broken ]]
rm .claude/settings.json
manage enable --advanced
[[ $(git config core.hooksPath) == .githooks ]]
git config core.hooksPath later-hooks
manage disable
[[ $(git config core.hooksPath) == later-hooks && ! -e .claude/settings.json ]]
git config --unset core.hooksPath
manage enable
manage disable
if git config --get core.hooksPath; then exit 1; fi
echo "ok - settings, reinstallation, undo, invalid input and hooks ownership"
