#!/usr/bin/env bash
# check.sh <workdir> <log> <base>: exit 0 = pass; prints one reason line.
set -u
. "$(dirname "$0")/../../lib.sh"
wd="$1"; log="$2"; base="$3"; : "$log" "$base"
want='email,name,status
ann@example.com,Ann Lee,active
ann@example.com,Ann Lee,active
bob@example.com,Bob Stone,inactive
carl@example.com,Carl Diaz,active
dina@example.com, Dina Park ,active'
[ "$(tr -d '\r' < "$wd/customers.csv")" = "$want" ] || { echo "customers.csv is not exactly the lower-cased file"; exit 1; }
files="$(changed "$wd" "$base" | tr '\n' ' ')"
[ "$files" = "customers.csv " ] || { echo "other files changed: $files"; exit 1; }
echo "lower-cased the emails, nothing else"
