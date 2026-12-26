#!/usr/bin/env bash
# install.sh and `bloodtest update`, from files that lie here as those of a release do.
# usage: test/install.sh /path/to/bloodtest
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
bin=$(realpath "${1:-${BLOODTEST:-$here/build/bloodtest}}")
dir=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$dir"' EXIT
wrong=0
is() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "WRONG $1: expected '$2', got '$3'"; wrong=1; fi; }
has() { if grep -qE -- "$2" "$dir/out"; then echo "ok    $1"; else echo "WRONG $1: no '$2'"; sed 's/^/      /' "$dir/out"; wrong=1; fi; }
sums() { if command -v sha256sum > /dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }

is 'the program has the same script with it' "$(cat "$here/install.sh")" "$(sed -n '/^const INSTALL: str = r#"/,/^"#$/p' "$here/src/update.blood" | sed '1s/^const INSTALL: str = r#"//; $d')"
case "$(uname -s) $(uname -m)" in "Darwin arm64") host=macos-arm64 ;; "Linux x86_64") host=linux-x86_64 ;; *) host=linux-arm64 ;; esac
mkdir "$dir/release" "$dir/new"
version=$("$bin" --version)
printf '#!/bin/sh\necho "%s"\n' "$version" > "$dir/new/bloodtest"; chmod +x "$dir/new/bloodtest"
tar -czf "$dir/release/bloodtest-$host.tar.gz" -C "$dir/new" bloodtest
(cd "$dir/release" && sums bloodtest-*.tar.gz > SHA256SUMS)
export BLOODTEST_FROM="file://$dir/release" BLOODTEST_DIR="$dir/a folder/bin"
sh "$here/install.sh" > "$dir/out" 2>&1
has 'it installs, also below a folder with a space' "^$version is in "
has 'and says that the folder is not in PATH' 'not in PATH yet'
is 'it runs' "$version" "$("$BLOODTEST_DIR/bloodtest" --version)"
is 'nothing else is left there' bloodtest "$(ls -A "$BLOODTEST_DIR")"

echo changed >> "$dir/release/bloodtest-$host.tar.gz"
echo old > "$BLOODTEST_DIR/bloodtest"
if sh "$here/install.sh" > "$dir/out" 2>&1; then is 'a changed file is refused' refused installed; fi
has 'a changed file is refused' 'nothing was changed'
is 'and what was there stays' old "$(cat "$BLOODTEST_DIR/bloodtest")"
is 'with nothing beside it' bloodtest "$(ls -A "$BLOODTEST_DIR")"

tar -czf "$dir/release/bloodtest-$host.tar.gz" -C "$dir/new" bloodtest
(cd "$dir/release" && sums bloodtest-*.tar.gz > SHA256SUMS)
if head -c 4 "$bin" | grep -q '^#!'; then echo "      update is not tried: this one is a script around the program"; exit $wrong; fi
unset BLOODTEST_DIR
mkdir "$dir/own" && cp "$bin" "$dir/own/bloodtest" && ln -s own/bloodtest "$dir/link"
"$dir/link" update > "$dir/out" 2>&1
has 'update leaves the newest as it is' 'is the newest$'
BLOODTEST_VERSION=999.0.0 "$dir/link" update > "$dir/out" 2>&1 || true
has 'update replaces the program that a link leads to' "is in $dir/own\$"
is 'which is the new one now' same "$(cmp -s "$dir/new/bloodtest" "$dir/own/bloodtest" && echo same || echo another)"
exit $wrong
