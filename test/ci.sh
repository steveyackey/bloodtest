#!/usr/bin/env bash
# Checks `--since` and `watch` on a small repository.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
bin=${BLOODTEST:-$here/build/bloodtest}
dir=$(mktemp -d)
# There the audit speaks in another way.
unset GITHUB_ACTIONS
watcher=
trap '[ -z "$watcher" ] || { kill "$watcher"; wait "$watcher"; } 2> /dev/null || true; cd /; rm -rf "$dir" || true' EXIT
cd "$dir"
wrong=0
expect() { if [ "$2" = "$3" ]; then echo "ok: $1"; else echo "WRONG: $1: expected '$2', got '$3'"; wrong=1; fi; }
picked() { "$bin" list "$@" | sed -nE 's/^  ([^ ]+)  \(.*/\1/p' | tr '\n' ' ' | sed 's/ $//'; }

git init -q -b main .
git config user.email t@example.com
git config user.name t
printf 'module ex.com/m\n\ngo 1.24\n' > go.mod
for p in a b c; do mkdir $p; printf 'package %s\n\nfunc F() int { return 1 }\n' $p > $p/$p.go; printf 'package %s\n\nimport "testing"\n\nfunc TestF(t *testing.T) { F() }\n' $p > $p/${p}_test.go; done
printf 'package b\n\nimport "ex.com/m/a"\n\nfunc F() int { return a.F() }\n' > b/b.go
"$bin" list > /dev/null
git add -A && git commit -qm one
expect "nothing differs from the base" "" "$(picked --since main)"
git switch -qc work
echo '// a comment' >> a/a.go
git commit -qam comment
expect "a comment" "" "$(picked --since main)"
printf 'package a\n\nfunc F() int { return 2 }\n' > a/a.go
git commit -qam change
expect "a change and who uses it" "a b" "$(picked --since main)"
expect "without a base all is new" "a b c" "$(picked)"
echo 'package d' > c/new.go && sed -i.bak 's/package d/package c/' c/new.go && rm c/new.go.bak
expect "a file that is not committed" "a b c" "$(picked --since main)"
rm c/new.go
# The base moves on; what it changed is not this branch's.
git commit -qam graph && git switch -q main && printf 'package c\n\nfunc F() int { return 3 }\n' > c/c.go && git commit -qam other && git switch -q work || wrong=1
expect "the base has moved on" "a b" "$(picked --since main)"
git rm -q -r c && git commit -qm gone
expect "a removed package" "a b" "$(picked --since main)"
expect "the CI system's variables do not count" "$(GITHUB_SHA=1 picked --since main)" "$(GITHUB_SHA=2 picked --since main)"
"$bin" run --since main > out.txt && expect "it runs them" "2 passed, 0 failed, 0 unchanged" "$(tail -1 out.txt)"
rm out.txt
if "$bin" list --since nowhere > /dev/null 2>&1; then expect "an unknown base" fails passes; else expect "an unknown base" 2 $?; fi

# A test that uses what nobody can see.
mkdir e && printf 'package e\n\nimport ("os"; "testing")\n\nfunc TestE(t *testing.T) { if _, err := os.Stat("../.git/breaks"); err == nil { t.Fatal() } }\n' > e/e_test.go
git add -A && git commit -qm e
"$bin" run --since HEAD --audit > "$dir/.git/out" 2>&1 && expect "an audit in which nothing fails" "audit: 0 failed, and none of them would have been missed" "$(tail -1 "$dir/.git/out")"
touch .git/breaks
if "$bin" run --since HEAD --audit > "$dir/.git/out" 2>&1; then expect "an audit fails with its tests" fails passes; fi
expect "an audit names what would have been missed" "audit: go test e failed, though nothing that it is known to use has changed" "$(tail -1 "$dir/.git/out")"
expect "and how much would have been picked" 1 "$(grep -c 'audit: 0 of 3 would have been picked' "$dir/.git/out")"
rm .git/breaks
if "$bin" run --audit > /dev/null 2>&1; then expect "an audit needs a base" fails passes; else expect "an audit needs a base" 2 $?; fi

"$bin" watch > "$dir/.git/watch.log" 2>&1 &
watcher=$!
until_line() { for _ in $(seq 100); do grep -q "$1" .git/watch.log && return 0; sleep 0.1; done; echo "WRONG: no '$1'"; cat .git/watch.log; exit 1; }
until_line 'watching'
printf 'package b\n\nfunc F() int { return 9 }\n' > b/b.go
until_line '1 passed, 0 failed, 2 unchanged'
echo "ok: watch runs what a change reaches"
exit $wrong
