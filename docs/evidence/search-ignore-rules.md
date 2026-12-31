# Which hidden and git-ignored files does a search read?

Seen on 2026-12-31, macOS, with made-up data: Claude Code 2.1.358 (its built-in
ripgrep is 14.1.1) and ripgrep 15.1. No model was used: a fake API on 127.0.0.1
asked Claude Code for fixed Grep calls. The home folder was empty and the key a
dummy.

## 1. Claude Code's Grep, searching below the project root

`.gitignore` in the project root says `.env`. Each folder has a `.env`.

| Search path | `.env` files that were read |
|---|---|
| none, `.` or the root | none |
| `config` | `config/.env`, not the deeper ones |
| `config/in` | `config/in/.env`, not the deeper one |
| `config`, filter `!*.md` | `config/.env` |
| `config`, filter `*.md` or `!.env` | none |

So a file right in the search folder is read, although a rule above that folder
ignores it. The result was the same for rules in `.git/info/exclude`, `.ignore`
and `.rgignore`, and for a full rule (`/config/.env`). A rule in the search
folder's own `.gitignore` does count.

The cause is in ripgrep 14.1.1, when it runs as `rg ... .` inside the folder.
Other ways to name the folder, and ripgrep 15.1, do not do it:

| In the project | ripgrep 14.1.1 | ripgrep 15.1 |
|---|---|---|
| `cd config && rg --hidden -l FAKE .` | reads `config/.env` | does not |
| `cd config && rg --hidden -l FAKE` or `... ./` | does not | does not |
| `rg --hidden -l FAKE config` | does not | does not |

Two rules hold for both versions: if the search folder itself is ignored
(`in/`, search in `config/in`), its files are read, and an `.ignore` file above
the folder can take a rule back (`!.env`).

## 2. A shell `rg` without `--hidden`

A `-g` filter that names a hidden or git-ignored file makes ripgrep read it:
`rg -g 'config/**' FAKE` reads `config/.env`. The last filter that matches wins,
so `-g 'config/**' -g '!.env*'` does not. `--iglob` works like `-g`, but ignores
letter case and is applied after every `-g`. A hidden folder must be named too:
`-g 'prod*'` does not read `.secret/prod.env`. `*` stays in one folder, and a
filter with a `/` counts from the folder where `rg` runs.

## 3. Guard compared with the real tools

One secret in each project, so that one block cannot hide another miss.
"Before" is an unreleased step of this fix, not v0.7.0, so v0.7.0 gives other
numbers. "Extra" is a block although no secret was read.

| Calls | A secret was read | Missed before | Missed now | Extra before | Extra now |
|---|---|---|---|---|---|
| Claude Code Grep, 2880 | 480 | 60 | 0 | 266 | 272 |
| Shell `rg` with a filter, with and without `--hidden`, 2520 | 650 | 276 | 0 | 475 | 90 |

The 6 new extra blocks in the Grep row are all a search in `config` when the root
rule is `config/*`. The shell row has 5 new ones, all mixing `-g` and `--iglob`. Most other extra blocks in the Grep row are filters such as
`config/**` with the search path `config`: Claude Code counts them from the
search folder, the guard also from the project folder.

`rg --files -g 'config/**'` only lists names but is blocked too, because its
output is often passed on (`| xargs cat`). `rg --files -g '*.ts'` is not.

## Repeat it

    git show v0.7.0:hooks/pre-read-env-rewrite.sh > /tmp/before.sh
    RG=/path/to/rg-15 python3 docs/evidence/claude-grep-probe.py /tmp/before.sh hooks/pre-read-env-rewrite.sh

This compares v0.7.0 with your checkout. Without the `v0.7.0` tag, leave out the first guard. The fixed cases are in
`scripts/test-env-search-scope.sh`.

## Still missed

- A Git project inside the project (not a submodule). The outer `.gitignore`
  does not count there, but the guard thinks it does when the search starts in
  the outer project.
- A shell `rg` option is only read in its usual forms (`-g x`, `-gx`, `-lg x`,
  `--glob x`, `--glob=x`, `--iglob x`, `--iglob=x`). `--glob-case-insensitive`
  is not read, so with it `-g 'CONFIG/**'` is missed. A filter in a variable or a config file is not seen.
- Which ripgrep Antigravity uses is not known. The guard treats it as 15.1.
