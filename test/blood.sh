#!/usr/bin/env bash
# Packages of Blood side by side, each with a store of its own; what an ended run leaves behind;
# limits, what one reaches in another, rules, and the tool's version. usage: test/blood.sh [/path/to/bloodtest]
set -uo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
bt=${BLOODTEST:-${1:-$here/build/bloodtest}}
work=$(mktemp -d "${TMPDIR:-/tmp}/bloodtest-blood.XXXXXX")
trap 'rm -rf "$work"' EXIT
unset CI BLOOD_DB BLOOD_JOBS BLOOD_TEST_TIMEOUT_MS
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
bad=0
ok() { echo "ok    $1"; }
no() { echo "WRONG $1"; sed 's/^/      /' "$work/out" | tail -${2:-25}; bad=1; }
has() { if grep -qE -- "$2" "$work/out"; then ok "$1"; else no "$1"; fi; }
hasnt() { if grep -qE -- "$2" "$work/out"; then no "$1"; else ok "$1"; fi; }
run() { "$bt" "$@" >"$work/out" 2>&1; }
loops() { ps -A -ww -o command= | grep -v grep | grep -cE '/\.k2-cohort\.|\.blood-tmp-|--internal-arm64-test-worker'; }

export XDG_CACHE_HOME="$work/cache"
# Stores are kept here however full the disk is.
export BLOODTEST_STORES_GB=4

mkdir "$work/repo" && cd "$work/repo" || exit 1
git init -q
printf 'Workspace {\n    members: ["swap", "calm", "more"]\n}\n' >workspace.blood
for p in swap calm more; do mkdir $p; printf 'Package {\n    name: "%s"\n}\n' $p >$p/package.blood; done
cat >swap/lib.blood <<'E'
namespace swap;

const A: u32 = 10
const B: u32 = 3
fn g(a: u32, b: u32) -> u32 { if a > b { a - b - b } else { a + b + b } }
pub fn f() -> u32 { g(A, B) }
E
printf 'namespace swap;\n\ntest "f is four" { assert f() == 4 }\n' >swap/lib_tests.blood
printf 'namespace calm;\n\npub fn one() -> u32 { 1 }\n' >calm/lib.blood
printf 'namespace calm;\n\ntest "one" { assert one() == 1 }\n' >calm/calm_tests.blood
printf 'namespace more;\n\npub fn two() -> u32 { 2 }\n' >more/lib.blood
printf 'namespace more;\n\ntest "two is two" { assert two() == 2 }\n' >more/more_tests.blood
sed -i.bak 's/"one"/"one is one"/' calm/calm_tests.blood && rm calm/*.bak
git add -A && git commit -qm start

run; has "three packages pass, each by itself" '3 passed, 0 failed'
hasnt "a pass from nothing is for all" 'counts in this checkout only'
if [ "$(ls -d "$work"/cache/bloodtest/stores/*/*/ | wc -l | tr -d ' ')" = 4 ]; then ok "each has a store, and one is for compiling them"; else no "each has a store, and one is for compiling them"; fi
run; has "then nothing runs" '0 to run, 3 unchanged'
git worktree add -q ../other && (cd ../other && "$bt" >"$work/out" 2>&1); has "nor in another worktree" '0 to run, 3 unchanged'

sed -i.bak 's/{ 1 }/{ 2 - 1 }/' calm/lib.blood && rm calm/*.bak
run; has "an edit runs one package" '1 to run, 2 unchanged'
has "a pass on a warm store is for this checkout" '1 passed with what Blood had kept'
run; has "where it counts" '0 to run'
cp calm/lib.blood ../other/calm/
(cd ../other && "$bt" list >"$work/out" 2>&1); has "in another worktree it does not" '1 to run'
CI=1 "$bt" list >"$work/out" 2>&1; has "nor in CI" 'passed only with what Blood had kept'
run --fresh; has "--fresh runs it from nothing" '1 passed, 0 failed, 2 unchanged'
hasnt "and then it is for all" 'counts in this checkout only'
(cd ../other && "$bt" list >"$work/out" 2>&1); has "also in the other worktree" '0 to run'

# Blood 0.0.30 compiles for a test only what it uses.
printf 'fn unused() -> u32 { "x" }\n' >>calm/lib.blood
run; has "what no test uses has to compile too" 'failed: blood test calm'
git checkout -q calm
mkdir main && printf 'Package {\n    name: "main"\n    deps: [Dep { name: "calm", source: .Path { path: "../calm" } }]\n}\n' >main/package.blood
printf 'namespace main;\n\npub fn twice() -> u32 { calm.one() + calm.one() }\n' >main/lib.blood
run list; hasnt "a package without tests that no workspace names is left alone" 'blood check'
sed -i.bak 's/"more"/"more", "main"/' workspace.blood && rm workspace.blood.bak
run; has "one that it names is compiled" '^blood check main: passed'
run; has "once" '0 to run'
sed -i.bak 's/fn one() -> u32 { 1 }/fn one() -> u64 { 1 }/; s/$/ /' calm/lib.blood && rm calm/*.bak
run list; has "and again when what it uses changes" '^  main  '
run; has "which can break it" 'failed: blood check main'
mkdir side && printf 'Package {\n    name: "side"\n}\n' >side/package.blood && printf 'namespace side;\n\npub fn three() -> u32 { 3 }\n' >side/lib.blood
sed -i.bak 's/"main"/"main", "side"/' workspace.blood && rm workspace.blood.bak
run; has "of several without tests it says which is broken" '^blood check main: failed'
has "and which is not" '^blood check side: passed'
if [ "$(grep -c '^failed: blood check' "$work/out")" = 1 ]; then ok "only the broken one fails"; else no "only the broken one fails"; fi
git checkout -q calm && git add -A && git commit -qm more && run
printf 'fn unused() -> u32 { "x" }\n' >>side/lib.blood && echo 'pub fn four() -> u32 { 4 }' >>calm/lib.blood
run; has "beside a broken package the others are tested" '^1 passed, 1 failed'
run calm; has "and what was not asked for does not count" '0 to run'
echo 'pub fn five() -> u32 { 5 }' >>calm/lib.blood
run calm; has "nor does it stand in the way" '^1 passed, 0 failed'
has "but it is said" 'errors in packages that do not run now'
git checkout -q . && printf 'Workspace {\n    // "side" comes later\n    members: ["swap", "calm", "more"]\n}\n' >workspace.blood
run list; hasnt "a name in a comment is no member" 'side'
printf 'Workspace {\n    members: ["swap", "./*"]\n}\n' >workspace.blood
printf 'fn unused() -> u32 { "x" }\n' >>side/lib.blood
run; has "a pattern names packages too" 'failed: blood check side'
git reset -q --hard HEAD~1 && rm -rf main side
run

for f in $(find "$work"/cache/bloodtest/stores -path '*/db/k2*' -type f); do printf 'an older one' >"$f"; done
echo 'pub fn more() -> u32 { 1 }' >>calm/lib.blood
run; has "a store that Blood cannot read is made anew" '[1-9] passed, 0 failed'
git checkout -q calm
run

sed -i.bak 's/g(A, B)/g(B, A)/' swap/lib.blood && rm swap/*.bak
run --fresh; has "arguments that changed places fail from nothing" 'failed: blood test swap'
said=$(sed -n 's/^all it said is in //p' "$work/out" | head -1)
if [ -s "$said" ] && grep -q 'fail cases' "$said"; then ok "what it said is kept"; else no "what it said is kept"; fi
git checkout -q swap calm
# Its store still has the machine code of before, which fails.
run; has "put back it passes, whatever the store has kept" '0 failed'
run; has "and all is done" '0 to run'
sed -i.bak 's/== 4/== 5/' swap/lib_tests.blood && rm swap/*.bak
run; has "a real failure on a warm store is one" '0 passed, 1 failed'
git checkout -q swap
run; has "and it goes away again" '0 failed'

run nothing 2>/dev/null; has "a path that is not there" 'no such file or folder'
mkdir docs && echo hi >docs/a.md
run docs; code=$?
if [ $code = 2 ]; then has "a path without tests is an error" 'no tests at docs'; else no "a path without tests is an error ($code)"; fi

mkdir -p tools/lone && printf 'Package {\n    name: "lone"\n}\n' >tools/lone/package.blood
printf 'namespace lone;\n\ntest "alone" { assert "a".len() == 1 }\n' >tools/lone/lone_tests.blood
run tools; has "a package outside of the workspace runs too" '1 passed, 0 failed'
rm -r tools

# Tests that go on for ever.
before=$(loops)
cat >calm/loop_tests.blood <<'E'
namespace calm;

test "goes on" {
    let n: u64 = 0
    loop {
        if n == 18446744073709551615 { break }
        n = (n + 1) % 1000
    }
    assert n == 3
}
E
run --timeout 4; has "too long is said to be so" 'timed out: blood test calm'
has "and counted" '1 failed \(1 timed out\)'
run list --json; if python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert [r["path"] for r in d["run"]]==["calm"] and d["unchanged"]==2' "$work/out"; then ok "list --json"; else no "list --json"; fi
run list --summary; has "list --summary" '^blood test: 1 to run, about'
waits() { for _ in $(seq 100); do [ "$(loops)" -gt "$before" ] && return; sleep 0.2; done; echo "      no test program was seen"; bad=1; }
ends() { for _ in $(seq 50); do [ "$(loops)" -le "$before" ] && { ok "$1"; return; }; sleep 0.2; done; no "$1"; }
"$bt" --timeout 100 >"$work/out" 2>&1 & pid=$!
waits; kill -INT $pid; wait $pid; code=$?
if [ $code = 130 ]; then ok "ends when interrupted"; else no "ends when interrupted ($code)"; fi
ends "and leaves no test program behind"
"$bt" --timeout 100 >"$work/out" 2>&1 & pid=$!
waits; kill -KILL $pid; wait $pid 2>/dev/null
rm calm/loop_tests.blood
run; has "after one that was killed, the next run works" '0 failed'
ends "and ends what that one had left"
"$bt" list >"$work/out" 2>&1; has "all is well again" '0 to run'

# A tool that a signal ends has said nothing about the tests.
mkdir "$work/bin"
real=$(command -v blood)
printf '#!/bin/sh\n[ "$1" = pkg ] && { rm -f "%s/unfetched"; exit; }\n[ "$1" = test ] && [ -e "%s/unfetched" ] && { echo "refused request: x; run blood pkg fetch"; exit 1; }\n[ "$1" = test ] && [ -e "%s/deadly" ] && kill -9 $$\n[ "$1" = --version ] && [ -e "%s/newer" ] && { echo "blood 9.9.9"; exit; }\nexec "%s" "$@"\n' "$work" "$work" "$work" "$work" "$real" >"$work/bin/blood"
chmod +x "$work/bin/blood"
export PATH="$work/bin:$PATH"
run; has "the same version elsewhere changes nothing" '0 to run'
echo '// new' >>more/lib.blood; echo 'pub fn three() -> u32 { 3 }' >>more/lib.blood
touch "$work/deadly"; run; code=$?
has "a signal is no verdict" 'ended by signal 9, which is no verdict: mostly the system'
if [ $code = 1 ]; then has "but no success either" 'no result: blood test more'; else no "but no success either ($code)"; fi
rm "$work/deadly"; run; has "and it runs again" '1 passed, 0 failed'
touch "$work/unfetched"; run run --all; has "packages that are missing are fetched" '^3 passed, 0 failed'
touch "$work/newer" "$work/bin/blood"; run list; has "a new version runs all" '3 to run'
has "and says so" 'version of blood'
rm "$work/newer"; touch "$work/bin/blood"

# What one package reaches in another.
mkdir part; printf 'Package {\n    name: "part"\n    deps: [Dep { name: "more", source: .Path { path: "../more" } }]\n}\n' >part/package.blood
sed -i.bak 's/"more"/"more", "part"/' workspace.blood && rm ./*.bak
printf 'namespace part;\n\ntest "two" { assert more.two() == 2 }\n' >part/part_tests.blood
run; has "a package that uses another runs" ' 0 failed'
sed -i.bak 's/{ 3 }/{ 4 }/' more/lib.blood && rm more/*.bak
run list; has "what it does not use is not its concern" '^1 to run'
sed -i.bak 's/{ 2 }/{ 1 + 1 }/' more/lib.blood && rm more/*.bak
run list; has "what it uses is" '^2 to run'
has "and says by which way" 'changed: more/lib.blood'
run; has "both pass" '2 passed, 0 failed'

# Rules: where tests start, and which do not run here.
mkdir place; echo here >place/mark.txt
cat >part/place_tests.blood <<'E'
namespace part;

test "it starts in the folder that a rule says" {
    provide { std.sys.Host } { assert std.sys.Fs.read("mark.txt")?.len() == 5 }
}
E
run part; has "from the root it does not find the file" '0 passed, 1 failed'
echo 'runs part/** -> place' >bloodtest.rules
run part; has "from the folder of a rule it does" '1 passed, 0 failed'
echo 'skip calm/**' >>bloodtest.rules
run list; has "what a rule leaves out is said" '1 not run here'
run --all; hasnt "and not run" 'calm:'
rm -r bloodtest.rules part/place_tests.blood place

# A run for two machines.
run times; has "times are written" 'bloodtest.times is written'
"$bt" list --all --shard 1/2 >"$work/one" 2>&1; "$bt" list --all --shard 2/2 >"$work/two" 2>&1
cat "$work/one" "$work/two" >"$work/out"
n=$(grep -c '^  ' "$work/out"); u=$(grep '^  ' "$work/out" | sort -u | wc -l | tr -d ' ')
if [ "$n" = 4 ] && [ "$u" = 4 ]; then ok "two shards are the whole, and nothing twice"; else no "two shards are the whole, and nothing twice ($n, $u)"; fi
exit $bad
