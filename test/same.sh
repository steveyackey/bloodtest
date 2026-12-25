#!/usr/bin/env bash
# Rust: a test program that is the same as when it passed does not run again. Needs cargo and a linker.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
bin=${BLOODTEST:-$here/build/bloodtest}
dir=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$dir"' EXIT
export CARGO_HOME="${CARGO_HOME:-$dir/home}"
unset CI
wrong=0
put() { mkdir -p "$(dirname "$1")"; cat > "$1"; }
# What ran leaves its name in a file.
ran() { rm -f "$dir/ran"; "$bin" "$@" > "$dir/out" 2>&1 || true; [ -f "$dir/ran" ] && sort -u "$dir/ran" | tr '\n' ' ' | sed 's/ $//' || true; }
expect() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "WRONG $1: expected '$2', got '$3'"; sed 's/^/      /' "$dir/out" | tail -25; wrong=1; fi; }
mkdir "$dir/w" && cd "$dir/w" && git init -q .
export RAN="$dir/ran"
echo target/ > .gitignore
put Cargo.toml <<< $'[workspace]\nresolver = "2"\nmembers = ["base", "one", "two"]'
put base/Cargo.toml <<< $'[package]\nname = "base"\nversion = "0.1.0"\nedition = "2021"'
put base/src/lib.rs << 'END'
pub fn ran(name: &str) {
    use std::io::Write;
    let mut f = std::fs::OpenOptions::new().create(true).append(true).open(std::env::var("RAN").unwrap()).unwrap();
    writeln!(f, "{name}").unwrap();
}
pub fn first(x: f64) -> f64 { x.sin() }
pub fn second(x: f64) -> f64 { x + 2.0 }
END
for c in one two; do put $c/Cargo.toml <<< $'[package]\nname = "'$c$'"\nversion = "0.1.0"\nedition = "2021"\n[dependencies]\nbase = { path = "../base" }'; done
put one/src/lib.rs <<< 'pub fn f(x: f64) -> f64 { base::first(x) }'
put one/tests/f.rs <<< $'#[test]\nfn f() { base::ran("one"); assert!(one::f(std::hint::black_box(0.5)) < 0.5); }'
put two/src/lib.rs <<< 'pub fn g(x: f64) -> f64 { base::second(x) }'
put two/src/main.rs <<< 'fn main() { println!("{}", 7); }'
put two/data.txt <<< 'x'
put two/tests/g.rs <<< $'#[test]\nfn g() { base::ran("two"); assert!(two::g(1.0) > 2.5); }'
put two/tests/data.rs <<< $'#[test]\nfn d() { base::ran("data"); assert!(!std::fs::read_to_string("data.txt").unwrap().is_empty()); }'
put two/tests/bin.rs <<< $'#[test]\nfn b() { base::ran("bin"); assert!(std::process::Command::new(env!("CARGO_BIN_EXE_two")).status().unwrap().success()); }'

# Otherwise it matters to all.
echo 'data  two/data.txt  -> two/tests/data.rs' > bloodtest.rules
cargo generate-lockfile --offline 2> "$dir/out"

edit() { perl -0pi -e "$1" "$2"; }
expect "at first all run" "bin data one two" "$(ran)"
edit 's/x \+ 2\.0/x + 2.5/' base/src/lib.rs
expect "a function that one of them uses" "two" "$(ran)"
expect "and it says so" "1" "$(grep -c '3 are the same programs' "$dir/out")"
expect "all of them count as passed" "4 passed, 0 failed, 0 unchanged" "$(tail -1 "$dir/out")"
expect "and need not run again" "" "$(ran)"
edit 's/^pub fn second/\/\/ A word.\npub fn second/m' base/src/lib.rs
expect "a comment" "" "$(ran)"
edit 's/x\.sin\(\)/x.cos()/' base/src/lib.rs
expect "another function of the system's library" "one" "$(ran)"
expect "of which the test fails" "1" "$(grep -c '^failed: cargo test one/tests/f.rs' "$dir/out")"
expect "one that failed runs again, though it is the same" "one" "$(ran)"
edit 's/x\.cos\(\)/x.sin()/' base/src/lib.rs
expect "back as it was, where all had passed" "" "$(ran)"
echo y > two/data.txt
expect "data that one reads" "data" "$(ran)"
edit 's/, 7\)/, 8)/' two/src/main.rs
expect "a program that the tests of its crate can start" "bin data two" "$(ran)" # the three can
expect "--all runs all" "bin data one two" "$(ran run --all)"
edit 's/x \+ 2\.5/x + 2.0/' base/src/lib.rs
mkdir .cargo && echo '[target."cfg(all())"]
runner = ["env"]' > .cargo/config.toml
expect "with a runner of the repository's own, all run" "bin data one two" "$(ran)"
[ $wrong = 0 ] && echo "all as expected"
exit $wrong
