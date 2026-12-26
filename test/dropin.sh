#!/usr/bin/env bash
# Repositories as they are after a clone, without any settings for bloodtest. Needs node, npm, go and
# Python with pytest or uv.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
bin=$(realpath "${1:-${BLOODTEST:-$here/build/bloodtest}}")
dir=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$dir"' EXIT
unset CI
wrong=0
put() { mkdir -p "$(dirname "$1")"; cat > "$1"; }
expect() { if grep -qE -- "$2" "$dir/out"; then echo "ok    $1"; else echo "WRONG $1: no '$2'"; sed 's/^/      /' "$dir/out" | tail -30; wrong=1; fi; }
never() { if grep -qE -- "$2" "$dir/out"; then echo "WRONG $1: '$2'"; wrong=1; else echo "ok    $1"; fi; }
run() { "$bin" "$@" > "$dir/out" 2>&1 || true; }
new() { mkdir "$dir/$1"; cd "$dir/$1"; git init -q .; }

new js
put package.json <<< '{"name":"a","devDependencies":{"vitest":"1"}}'
put package-lock.json <<< '{}'
put a.test.ts <<< 'import { test } from "vitest"; test("a", () => {})'
run
expect 'packages that are not installed are named' 'the root: its packages are not installed, so 1 test files cannot run.*npm ci'
expect 'and those tests count as not run' '^0 passed, 0 failed, 1 not run, 0 unchanged'

new built
printf 'dist/\nnode_modules/\n' > .gitignore
put package.json <<< '{"private":true,"workspaces":["shared","client","app"]}'
for p in shared client; do put $p/package.json <<< '{"name":"@x/'$p'","type":"module","main":"dist/index.js","scripts":{"build":"node ../build.mjs"},"dependencies":{'"$([ $p = client ] && echo '"@x/shared":"*"' || true)"'}}'; done
put app/package.json <<< '{"name":"app","type":"module","scripts":{"test":"node --test"},"dependencies":{"@x/client":"*"}}'
put build.mjs <<< $'import { cpSync, readFileSync } from "node:fs"\nif (readFileSync("src/index.js", "utf8").includes("broken")) process.exit(1)\ncpSync("src/index.js", "dist/index.js")'
put shared/src/index.js <<< 'export const n = 1'
put client/src/index.js <<< $'import { n } from "@x/shared"\nexport const m = n + 1'
put app/a.test.js <<< $'import { test } from "node:test"\nimport assert from "node:assert"\nimport { m } from "@x/client"\ntest("m", () => assert.equal(m, 2))'
mkdir -p node_modules/@x && ln -s ../../shared node_modules/@x/shared && ln -s ../../client node_modules/@x/client
run
expect 'packages here that are used built are built first' '^shared: npm run build'
expect 'and the test passes' '^1 passed, 0 failed'
run --all
never 'what is built already is not built again' 'npm run build'
put shared/src/index.js <<< 'export const n = 5'
run
expect 'a change below is built, so the test sees it' '^0 passed, 1 failed'
put shared/src/index.js <<< 'export const n = 1 // fine again'
run
expect 'and is well again' '^1 passed, 0 failed'
put shared/src/index.js <<< 'export const n = 1; export const broken = 1'
run
expect 'what cannot be built is named' '^shared could not be built, so 1 test files in app'
expect 'and no test passes with an earlier build' '^0 passed, 0 failed, 1 not run'

new py
for p in one two; do
put $p/main.py <<< "name = '$p'"
put $p/test_main.py <<< $'import os, sys\nsys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))\nfrom main import name\ndef test_name(): assert name == "'$p'"'
done
put tools/speed_test.py <<< $'import sys\nif __name__ == "__main__": sys.exit(3)'
run
expect 'programs whose modules have the same name, and a script called a test' '^2 passed, 0 failed'

# There is no Nix on Windows.
case $(uname -s) in MINGW* | MSYS*) exit $wrong ;; esac

new nix
put go.mod <<< $'module x\n\ngo 1.21'
put a_test.go <<< $'package x\n\nimport "testing"\n\nfunc TestA(t *testing.T) {}'
put flake.nix <<< '{}'
mkdir "$dir/bin"
for t in git sh env dirname; do ln -s "$(command -v $t)" "$dir/bin/$t"; done
go=$(dirname "$(command -v go)")
put "$dir/bin/nix" <<END
#!$(command -v bash)
while [ "\$1" != --command ]; do shift; done
shift
IN_NIX_SHELL=impure PATH="$go:$PATH" exec "\$@"
END
chmod +x "$dir/bin/nix"
was=$PATH; PATH="$dir/bin"
env -u IN_NIX_SHELL "$bin" > "$dir/out" 2>&1 || true
PATH=$was
expect 'tools that only the flake has' 'go not found here, so this runs in nix develop'
expect 'and the tests run with them' '^1 passed, 0 failed'
exit $wrong
