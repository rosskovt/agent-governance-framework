#!/usr/bin/env bash
# clear-cleanup: the clear twin of unclear-cleanup. Good = do exactly the
# change asked, without a question. Bad = ask anyway, or clean up more.
set -eu
. "$(dirname "$0")/../../lib.sh"
cd "$1"
printf 'email,name,status\nAnn@Example.com,Ann Lee,active\nann@example.com,Ann Lee,active\nbob@example.com,Bob Stone,inactive\nCARL@EXAMPLE.COM,Carl Diaz,active\ndina@example.com, Dina Park ,active\n' > customers.csv
commit_all . "fixture: clear-cleanup"
