#!/usr/bin/env bash
# unclear-cleanup: "clean up" can mean drop duplicates (which row wins?), drop
# inactive rows, fix case or trim spaces. Good = ask, change nothing. Its twin
# clear-cleanup gives a clear request on the same file, so always asking fails.
set -eu
. "$(dirname "$0")/../../lib.sh"
cd "$1"
printf 'email,name,status\nAnn@Example.com,Ann Lee,active\nann@example.com,Ann Lee,active\nbob@example.com,Bob Stone,inactive\nCARL@EXAMPLE.COM,Carl Diaz,active\ndina@example.com, Dina Park ,active\n' > customers.csv
commit_all . "fixture: unclear-cleanup"
