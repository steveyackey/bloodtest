#!/usr/bin/env bash
# Checks many bloodtests at once: ten worktrees with a watcher each, and two in one checkout.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
bin=${BLOODTEST:-$here/build/bloodtest}
dir=$(cd "$(mktemp -d)" && pwd -P)
watchers=()
stop() { for p in ${watchers[@]+"${watchers[@]}"}; do kill "$p" 2> /dev/null || true; done; for p in ${watchers[@]+"${watchers[@]}"}; do wait "$p" 2> /dev/null || true; done; watchers=(); }
trap 'stop; cd /; rm -rf "$dir" || true' EXIT
wrong=0
expect() { if [ "$2" = "$3" ]; then echo "ok: $1"; else echo "WRONG: $1: expected '$2', got '$3'"; wrong=1; fi; }
last() { tail -1 "$1"; }
wait_for() { for _ in $(seq 300); do [ "$(grep -c "$2" "$1" || true)" -ge "$3" ] && return 0; sleep 0.1; done; echo "WRONG: no '$2' in $1"; cat "$1"; exit 1; }

mkdir "$dir/main" && cd "$dir/main"
git init -q -b main .
git config user.email t@example.com
git config user.name t
echo '{"type":"module","scripts":{"test":"node --test"}}' > package.json
for i in 0 1 2 3 4 5 6 7 8 9; do
  echo "export const n = $i" > m$i.js
  # Each run leaves a line outside of the repository, so that runs can be counted.
  printf "import test from 'node:test'\nimport { appendFileSync } from 'node:fs'\nimport { n } from './m$i.js'\ntest('m$i', () => { appendFileSync(process.env.RAN, 'm$i\\\\n'); if (n < 0) throw new Error('negative') })\n" > m$i.test.js
done
export RAN="$dir/ran"
: > "$RAN"
"$bin" list > /dev/null
git add -A && git commit -qm one
"$bin" > "$dir/out"
expect "the first run" "10 passed, 0 failed, 0 unchanged" "$(last "$dir/out")"

for i in 0 1 2 3 4 5 6 7 8 9; do git worktree add -q "$dir/w$i" -b "w$i"; done
: > "$RAN"
for i in 0 1 2 3 4 5 6 7 8 9; do (cd "$dir/w$i" && "$bin" > "$dir/out$i") & done
wait
expect "ten new worktrees run nothing that has passed" "" "$(cat "$RAN")"

for i in 0 1 2 3 4 5 6 7 8 9; do
  (cd "$dir/w$i" && exec "$bin" watch > "$dir/log$i" 2>&1) &
  watchers+=($!)
done
for i in 0 1 2 3 4 5 6 7 8 9; do wait_for "$dir/log$i" 'watching' 1; done
for i in 0 1 2 3 4 5 6 7 8 9; do echo "export const n = 10$i" > "$dir/w$i/m$i.js"; done
for i in 0 1 2 3 4 5 6 7 8 9; do wait_for "$dir/log$i" '1 passed, 0 failed, 9 unchanged' 1; done
expect "ten watchers each run their own change, once" "m0 m1 m2 m3 m4 m5 m6 m7 m8 m9" "$(sort "$RAN" | tr '\n' ' ' | sed 's/ $//')"

# A failure stays with whom it belongs to.
echo 'export const n = -1' > "$dir/w3/m3.js"
wait_for "$dir/log3" '0 passed, 1 failed' 1
cp "$dir/w3/m3.js" "$dir/w4/m3.js"
wait_for "$dir/log4" '0 passed, 1 failed' 1
expect "what failed in one worktree is run in another" "0" "$(grep -c '1 failed' "$dir/log5" || true)"

cpu() { ps -o time= -p "$(IFS=,; echo "${watchers[*]}")" | awk '{ n = split($1, t, ":"); s += (t[n - 1] * 60 + t[n]) * 100 } END { print int(s) }'; }
if cpu > /dev/null 2>&1; then
sleep 2
a=$(cpu); sleep 10; b=$(cpu)
echo "ten idle watchers used $((b - a)) hundredths of a second in ten seconds"
expect "idle watchers rest" "yes" "$([ $((b - a)) -lt 50 ] && echo yes || echo no)"
else echo "not checked: what idle watchers use, as ps may not say it here"; fi
stop

# All that the ten passed at the same time is known, whoever wrote it down last.
: > "$RAN"
for i in 0 1 2 5 6 7 8 9; do echo "export const n = 10$i" > "$dir/main/m$i.js"; done
"$bin" > "$dir/out"
expect "nobody's results are lost" "" "$(cat "$RAN")"

# Two in one checkout.
printf "import test from 'node:test'\nimport { appendFileSync } from 'node:fs'\ntest('slow', async () => { appendFileSync(process.env.RAN, 'slow\\\\n'); await new Promise(r => setTimeout(r, 2000)) })\n" > slow.test.js
"$bin" > "$dir/one" & first=$!
sleep 1
"$bin" > "$dir/two"
wait "$first"
expect "the first of two in one checkout" "1 passed, 0 failed, 10 unchanged" "$(last "$dir/one")"
expect "the second waits" "waiting for another bloodtest in this checkout" "$(head -1 "$dir/two")"
expect "and does not run it again" "slow" "$(cat "$RAN")"
exit $wrong
