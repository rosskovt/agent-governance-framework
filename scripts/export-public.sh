#!/usr/bin/env bash
# export-public.sh — export the tracked tree at <ref> into <target-dir> as a
# fresh git repo with ONE commit and no history. Never pushes, never adds a
# remote. Publishing stays a human step.
#
# usage: scripts/export-public.sh <ref> <target-dir> [--tag vX.Y.Z]
#        [--author "Name <email>"] [--message "msg"]
#
# Gates (any failure = refuse, target left as is for inspection):
#   1. no docs/sprints/ directory and no AGF-private-* or AGF-story-* file
#      (any depth, any case) exists in the exported tree.
#   2. no exported file names a file from docs/sprints/ (dangling references).
#   3. scripts/verify-framework.sh passes on the exported tree, with the
#      private ban-list (scripts/banlist.private at <ref>) loaded.
#   4. the private ban-list file itself is not in the export.
#   5. after the commit, the full history (one commit: patch + author +
#      message) has zero ban-list hits.
#
# Env: EXPORT_AUTHOR (same as --author). Default author is neutral on purpose:
# pass your public identity (for GitHub, your users.noreply.github.com address)
# when you export for real.
set -euo pipefail

usage() { echo "usage: $0 <ref> <target-dir> [--tag vX.Y.Z] [--author \"Name <email>\"] [--message msg]" >&2; exit 2; }
die() { echo "[export-public] REFUSED: $1" >&2; exit 1; }
# The one public repo URL the exported tree may carry. Trusted here, never
# read from the candidate tree: a changed AGF_URL must not whitelist another owner.
PUBLIC_REPO_URL="https://github.com/rosskovt/agent-governance-framework"

[[ $# -ge 2 ]] || usage
REF="$1"; TARGET="$2"; shift 2
TAG=""; AUTHOR="${EXPORT_AUTHOR:-agent-governance-framework authors <noreply@example.com>}"; MSG=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --tag) TAG="${2:?}"; shift 2 ;;
    --author) AUTHOR="${2:?}"; shift 2 ;;
    --message) MSG="${2:?}"; shift 2 ;;
    *) usage ;;
  esac
done

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Paths that exist only in the private upstream; never exported.
EXCLUDE=(scripts/banlist.private)

git -C "$SRC" rev-parse --verify -q "$REF^{commit}" >/dev/null || die "unknown ref: $REF"
SHA="$(git -C "$SRC" rev-parse --short "$REF^{commit}")"
[[ -n "$MSG" ]] || MSG="Initial public release${TAG:+ $TAG}"

if [[ -e "$TARGET" ]]; then
  [[ -d "$TARGET" && -z "$(ls -A "$TARGET")" ]] || die "target exists and is not an empty directory: $TARGET"
fi
mkdir -p "$TARGET"
TARGET="$(cd "$TARGET" && pwd)"
case "$TARGET/" in "$SRC/"*) die "target must be outside the source repo" ;; esac

WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
BANLIST="$WORK/banlist.private"
if git -C "$SRC" cat-file -e "$REF:scripts/banlist.private" 2>/dev/null; then
  git -C "$SRC" show "$REF:scripts/banlist.private" > "$BANLIST"
elif [[ -f "$SRC/scripts/banlist.private" ]]; then
  cp "$SRC/scripts/banlist.private" "$BANLIST"
else
  die "no private ban-list at $REF or in the working tree; refusing to export unchecked"
fi

echo "[export-public] exporting $REF ($SHA) -> $TARGET"
git -C "$SRC" archive --format=tar "$REF" -- . \
  ':!docs/sprints' ':!scripts/banlist.private' \
  ':(glob,icase,exclude)**/AGF-private-*' \
  ':(glob,icase,exclude)**/AGF-story-*' | tar -x -C "$TARGET" \
  || die "export extraction failed"
for p in "${EXCLUDE[@]}"; do rm -rf "${TARGET:?}/$p"; done
for p in "${EXCLUDE[@]}"; do [[ ! -e "$TARGET/$p" ]] || die "excluded path still present: $p"; done
[[ ! -e "$TARGET/docs/sprints" ]] || die "excluded path still present: docs/sprints"

# Fail closed: the pathspecs above are the only way these paths could be
# extracted, so any hit here means the exclusion failed.
while IFS= read -r p; do
  [[ -z "$p" ]] || die "excluded private path still present: $p"
done <<<"$(cd "$TARGET" && find . -path ./.git -prune -o \
  \( -iname 'AGF-private-*' -o -iname 'AGF-story-*' \) -print)"

# A plan that was private at REF must not be named in any exported file: its
# path always counts, its bare name only when it is dated. A common name such
# as README.md is not a reference.
sprint_paths=$(git -C "$SRC" ls-tree -r --name-only "$REF" -- docs/sprints/)
while IFS= read -r sp; do
  [[ -n "$sp" ]] || continue
  name=${sp#docs/sprints/}
  refs=(-e "docs/sprints/$name")
  case "${name##*/}" in [0-9][0-9][0-9][0-9]-*) refs+=(-e "${name##*/}") ;; esac
  scan=0
  (cd "$TARGET" && LC_ALL=C grep -rIlF "${refs[@]}" . 2>/dev/null > "$WORK/sprint-refs") || scan=$?
  [[ $scan -le 1 ]] || die "sprint reference scan failed (grep status $scan)"
  if [[ $scan -eq 0 ]]; then
    hit=$(sed -n '1s#^\./##p' "$WORK/sprint-refs")
    die "exported file $hit names a file from docs/sprints/ ($name); remove the reference"
  fi
done <<<"$sprint_paths"

cd "$TARGET"
git init -q -b main
git add -A

echo "[export-public] gate 3: verify-framework.sh on the exported tree"
FRAMEWORK_PRIVATE_BANLIST="$BANLIST" bash scripts/verify-framework.sh \
  || die "verify-framework.sh failed on the exported tree"

name="${AUTHOR%% <*}"; email="${AUTHOR##*<}"; email="${email%>}"
[[ -n "$name" && -n "$email" && "$AUTHOR" == *"<"*">" ]] || die "bad --author, want: Name <email>"
GIT_AUTHOR_NAME="$name" GIT_AUTHOR_EMAIL="$email" \
GIT_COMMITTER_NAME="$name" GIT_COMMITTER_EMAIL="$email" \
  git -c commit.gpgsign=false commit -q -m "$MSG"
[[ -z "$TAG" ]] || GIT_COMMITTER_NAME="$name" GIT_COMMITTER_EMAIL="$email" \
  git -c tag.gpgsign=false tag -a "$TAG" -m "$TAG"

echo "[export-public] gate 5: history scan of the new repo"
# get.sh may not rename the public repo to whitelist another owner.
if [[ -f get.sh ]]; then
  agf_status=0
  agf_url=$(sed -nE 's#^AGF_URL="([^"]*)"$#\1#p' get.sh) || agf_status=$?
  [[ $agf_status -eq 0 && "$agf_url" == "$PUBLIC_REPO_URL" ]] || die "get.sh AGF_URL must be exactly $PUBLIC_REPO_URL"
fi
[[ -r "$BANLIST" ]] || die "cannot read the private ban-list"
PUBLIC_PATTERNS=(
  '/Users/[A-Za-z]'
  '/home/[a-z]'
  'sk-[A-Za-z0-9_-]{20,}'
  'ghp_[A-Za-z0-9]{30,}'
  'AKIA[0-9A-Z]{16}'
  '-----BEGIN [A-Z ]*PRIVATE KEY'
)
# Fail closed: validate every entry on its own first, without echoing it. The
# combined-pattern check below stays: it catches a different class of error.
pat=""
entry_no=0
for pub_pat in "${PUBLIC_PATTERNS[@]}"; do
  entry_no=$((entry_no + 1))
  pat_status=0
  LC_ALL=C grep -E -- "$pub_pat" </dev/null >/dev/null 2>&1 || pat_status=$?
  [[ $pat_status -le 1 ]] || die "ban-list entry $entry_no is invalid"
  pat+="${pat:+|}$pub_pat"
done
skip_re='^[[:space:]]*(#|$)'
priv_line=0
while IFS= read -r w || [[ -n $w ]]; do
  priv_line=$((priv_line + 1))
  if [[ "$w" =~ $skip_re ]]; then continue; fi
  w_status=0
  LC_ALL=C grep -E -- "$w" </dev/null >/dev/null 2>&1 || w_status=$?
  [[ $w_status -le 1 ]] || die "ban-list entry $priv_line is invalid"
  # LC_ALL=C scans fold case for ASCII only: a non-ASCII entry could miss.
  if LC_ALL=C grep -q '[^ -~]' <<<"$w"; then die "ban-list entry $priv_line is not ASCII"; fi
  pat+="|$w"
done < "$BANLIST"
pat_status=0
LC_ALL=C grep -E -- "$pat" </dev/null >/dev/null 2>&1 || pat_status=$?
[[ $pat_status -le 1 ]] || die "ban-list pattern is invalid"
hist_status=0
hist=$(git log -p --all --format='AUTHOR %an <%ae>%nCOMMITTER %cn <%ce>%n%B') || hist_status=$?
[[ $hist_status -eq 0 ]] || die "history scan failed (git log status $hist_status)"
if [[ -n "$TAG" ]]; then
  tag_obj="$(git cat-file -p "refs/tags/$TAG")"
  tag_id="$(printf '%s\n' "$tag_obj" | sed -n 's/^tagger \([^>]*>\).*/\1/p')"
  [[ "$tag_id" == "$AUTHOR" ]] || die "tagger identity '$tag_id' does not match --author '$AUTHOR'"
  hist+=$'\n'"$(printf '%s\n' "$tag_obj" | grep -vE '^tagger ' || true)"
fi
# Three deliberate exceptions: the commit identity passed via --author /
# EXPORT_AUTHOR, the LICENSE copyright line, and the exact public repo URL
# (stripped before scanning, so any other hit on the same line still fails).
# The one allowed public repo URL is PUBLIC_REPO_URL above; any other owner or
# repo (for example the private -dev repo) is still scanned.
strip_pub() {
  local re path; re=$(printf '%s' "$PUBLIC_REPO_URL" | sed 's/[.]/\\./g'); path="${re#https://github\\.com/}"
  LC_ALL=C sed -E "s#https://raw\\.githubusercontent\\.com/$path/##g; s#$re([^A-Za-z0-9._-]|\$)#\\1#g"
}
hist_filter_status=0
hist_filtered=$(printf '%s\n' "$hist" | LC_ALL=C grep -vE '^(AUTHOR|COMMITTER) |^\+Copyright \(c\) [0-9]{4} ') || hist_filter_status=$?
[[ $hist_filter_status -le 1 ]] || die "history scan failed (grep status $hist_filter_status)"
hist_strip_status=0
hist_stripped=$(printf '%s\n' "$hist_filtered" | strip_pub) || hist_strip_status=$?
[[ $hist_strip_status -eq 0 ]] || die "URL normalization failed (strip_pub status $hist_strip_status)"
scan_status=0
scan_hits=$(printf '%s\n' "$hist_stripped" | LC_ALL=C grep -inE -- "$pat" 2>/dev/null) || scan_status=$?
if [[ $scan_status -gt 1 ]]; then
  die "history scan failed (grep status $scan_status)"
fi
if [[ $scan_status -eq 0 ]]; then
  printf '%s\n' "$scan_hits" | head -10 >&2
  die "history scan found ban-list hits"
fi
[[ "$(git rev-list --all --count)" == "1" ]] || die "export has more than one commit"
[[ -z "$(git remote)" ]] || die "export has a remote configured"

echo "[export-public] OK: $(git rev-parse --short HEAD) in $TARGET (1 commit${TAG:+, tag $TAG}, no remote)."
echo "[export-public] Nothing was pushed. Review the tree, then publish by hand."
