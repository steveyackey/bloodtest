#!/usr/bin/env bash
# Proofs in Lean and TLA+, and how Rust and Blood report what failed, with their real tools.
#
#     nix develop -c test/proofs.sh [path of bloodtest]
set -euo pipefail

bin=$(realpath "${1:-build/bloodtest}")
work=$(mktemp -d)
work=$(cd "$work" && pwd -P)
trap 'rm -rf "$work" "$work.log"' EXIT
cd "$work"
git init -q -b main .
put() { mkdir -p "$(dirname "$1")"; cat >"$1"; }

put .gitignore <<<$'target/\n.lake/\nstates/'
# Lean, with a library
put lean/lakefile.toml <<<$'name = "rank"\n[[lean_lib]]\nname = "Rank"'
put lean/Rank.lean <<<$'import Rank.Base\nimport Rank.Other'
put lean/Rank/Base.lean <<<$'def one := 1\ntheorem two : one + one = 2 := rfl'
put lean/Rank/Other.lean <<<$'theorem same (n : Nat) : n = n := rfl'
# TLA+: a model that holds, and one that has to go wrong
put tla/Count.tla <<'END'
---- MODULE Count ----
EXTENDS Naturals
CONSTANT Max
VARIABLE n
Init == n = 0
Next == n < Max /\ n' = n + 1
Spec == Init /\ [][Next]_n
Small == n <= 3
====
END
put tla/Count.cfg <<<$'SPECIFICATION Spec\nCONSTANT Max = 3\nINVARIANT Small\nCHECK_DEADLOCK FALSE'
put tla/CountFar.cfg <<<$'\\* bloodtest: must fail\nSPECIFICATION Spec\nCONSTANT Max = 9\nINVARIANT Small\nCHECK_DEADLOCK FALSE'
# Rust
put rs/Cargo.toml <<<$'[workspace]\nmembers = ["a", "b"]\nresolver = "2"'
put rs/a/Cargo.toml <<<$'[package]\nname = "a"\nversion = "0.1.0"\nedition = "2021"'
put rs/a/src/lib.rs <<<$'pub fn one() -> u32 { 1 }\n#[cfg(test)]\nmod tests { #[test] fn is_one() { assert_eq!(super::one(), 1) } }'
put rs/a/tests/first.rs <<<$'#[test] fn first() { assert_eq!(a::one(), 1) }'
put rs/a/tests/second.rs <<<$'#[test] fn second() { assert!(a::one() < 9) }'
put rs/b/Cargo.toml <<<$'[package]\nname = "b"\nversion = "0.1.0"\nedition = "2021"\n[dependencies]\na = { path = "../a" }'
put rs/b/src/lib.rs <<<$'#[test]\nfn two() { assert_eq!(a::one() + 1, 2) }'
(cd rs && cargo generate-lockfile --quiet)
# Blood
put bl/workspace.blood <<<'Workspace { members: ["p", "q", "r"] }'
for p in p q r; do
    put bl/$p/package.blood <<<"Package { name: \"$p\" }"
    put bl/$p/$p.blood <<<"namespace $p;"$'\npub fn one() -> u64 { 1 }\ntest "one of '$p$'" { assert one() == 1 }'
done

# A manifest that the first run writes would, rightly, make the proofs run again.
(cd lean && lake update >/dev/null 2>&1)

fails=0
would() { "$bin" list | sed -n 's/^  \([^ ]*\)  (.*/\1/p' | sort | tr '\n' ' ' | sed 's/ $//'; }
expect() {
    local got; got=$(would)
    if [ "$got" = "$2" ]; then echo "ok    $1"; else echo "WRONG $1"; echo "  want: $2"; echo "  got:  $got"; fails=$((fails + 1)); fi
}
passes() {
    if "$bin" >"$work.log" 2>&1; then echo "ok    $1"; else echo "WRONG $1"; cat "$work.log"; fails=$((fails + 1)); fi
}
fails_() {
    if "$bin" >"$work.log" 2>&1; then echo "WRONG $1"; cat "$work.log"; fails=$((fails + 1)); else echo "ok    $1"; fi
}
swap() { sed "s/$2/$3/" "$1" >"$work.log" && cat "$work.log" >"$1"; }

passes "everything passes at first, also what has to go wrong"
expect "nothing to do then" ""

printf '\n-- said again\n' >>lean/Rank/Base.lean
swap tla/Count.tla '^Small' '\\* said again\nSmall'
expect "comments run nothing" ""
echo 'theorem more : one = 1 := rfl' >>lean/Rank/Base.lean
expect "lean: a module and what imports it" "lean/Rank.lean lean/Rank/Base.lean"
passes "they hold"
echo 'theorem hole : one = 2 := sorry' >>lean/Rank/Base.lean
fails_ "a proof with a hole is none"
swap lean/Rank/Base.lean '^theorem hole.*' ''
passes "without it all holds"

swap tla/Count.tla 'n <= 3' 'n <= 99'
expect "tla+: every model of the module" "tla/Count.cfg tla/CountFar.cfg"
fails_ "what has to go wrong does not any more"
expect "and only that is told" "tla/CountFar.cfg"
swap tla/Count.tla 'n <= 99' 'n <= 3'
passes "it does again"

swap rs/a/src/lib.rs 'super::one(), 1' '1, super::one()'
expect "rust: a crate's own tests" "rs/a/src"
passes "they pass"
swap rs/a/tests/first.rs ', 1)' ', 2)'
swap rs/b/src/lib.rs '+ 1, 2' '+ 1, 1 + 1'
expect "rust: one file of tests, and another crate" "rs/a/tests/first.rs rs/b/src"
fails_ "one of them fails"
expect "rust says which" "rs/a/tests/first.rs"
swap rs/a/tests/first.rs ', 2)' ', 1)'
passes "and passes"

for p in p q r; do echo 'pub fn two() -> u64 { 2 }' >>bl/$p/$p.blood; done
swap bl/q/q.blood 'one() == 1' 'one() == 2'
expect "blood: three packages" "bl/p bl/q bl/r"
fails_ "one of them fails"
expect "blood says which" "bl/q"
[ "$(grep -c '^query' "$work.log")" = 1 ] && echo "ok    from one run" || { echo "WRONG each package was run alone"; fails=$((fails + 1)); }
swap bl/q/q.blood 'one() == 2' 'one() == 1'
passes "and passes"
expect "and all is done" ""

[ $fails = 0 ] && echo "all as expected" || { echo "$fails wrong"; exit 1; }
