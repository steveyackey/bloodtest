#!/usr/bin/env bash
# Builds a repository with all six languages, and checks with their real tools which tests run
# after which change. Takes the network for vitest and xunit.
#
#     nix develop -c test/e2e.sh [path of bloodtest]
set -euo pipefail

bin=$(realpath "${1:-build/bloodtest}")
work=$(mktemp -d)
work=$(cd "$work" && pwd -P)
trap 'rm -rf "$work" "$work.log" "$work.clone"' EXIT
cd "$work"
git init -q -b main .
put() { mkdir -p "$(dirname "$1")"; cat >"$1"; }

put .gitignore <<<$'node_modules/\n__pycache__/\n.pytest_cache/\nbin/\nobj/\ntarget/\n.blood/'
# TypeScript
put web/package.json <<<'{"name":"web","type":"module","devDependencies":{"vitest":"^3"}}'
put web/tsconfig.json <<<$'{\n  // comment\n  "compilerOptions": {"baseUrl": ".", "paths": {"@/*": ["src/*"]}}\n}'
put web/vitest.config.ts <<<'export default { resolve: { alias: { "@": new URL("./src", import.meta.url).pathname } } }'
put web/src/add.ts <<<'export const add = (a: number, b: number) => a + b'
put web/src/twice.ts <<<$'import { add } from "@/add"\nexport const twice = (a: number) => add(a, a)'
put web/src/name.ts <<<'export const name = "web"'
put web/src/twice.test.ts <<<$'import { expect, test } from "vitest"\nimport { twice } from "./twice.js"\ntest("twice", () => expect(twice(2)).toBe(4))'
put web/src/name.test.ts <<<$'import { expect, test } from "vitest"\nimport { name } from "./name"\ntest("name", () => expect(name).toBe("web"))'
# Python
put api/pyproject.toml <<<$'[tool.pytest.ini_options]\npythonpath = ["src"]'
put api/src/app/__init__.py <<<''
put api/src/app/tax.py <<<$'def tax(n):\n    return n * 2'
put api/src/app/cart.py <<<$'from . import tax\n\ndef total(n):\n    return n + tax.tax(n)'
put api/src/app/user.py <<<$'def user():\n    return "ann"'
put api/tests/test_cart.py <<<$'from app.cart import total\n\ndef test_total():\n    assert total(1) == 3'
put api/tests/test_user.py <<<$'from app.user import user\n\ndef test_user():\n    assert user() == "ann"'
# Go
put svc/go.mod <<<$'module example.com/svc\n\ngo 1.21'
put svc/lib/lib.go <<<$'package lib\n\nfunc One() int { return 1 }'
put svc/lib/lib_test.go <<<$'package lib\n\nimport "testing"\n\nfunc TestOne(t *testing.T) {\n\tif One() != 1 {\n\t\tt.Fatal()\n\t}\n}'
put svc/use/use.go <<<$'package use\n\nimport "example.com/svc/lib"\n\nfunc Two() int { return lib.One() + 1 }'
put svc/use/use_test.go <<<$'package use\n\nimport "testing"\n\nfunc TestTwo(t *testing.T) {\n\tif Two() != 2 {\n\t\tt.Fatal()\n\t}\n}'
# Rust
put rs/Cargo.toml <<<$'[workspace]\nmembers = ["core", "tool"]\nresolver = "2"'
put rs/core/Cargo.toml <<<$'[package]\nname = "e-core"\nversion = "0.1.0"\nedition = "2021"'
put rs/core/src/lib.rs <<<$'pub fn one() -> u32 { 1 }\n#[test]\nfn is_one() { assert_eq!(one(), 1) }'
put rs/tool/Cargo.toml <<<$'[package]\nname = "e-tool"\nversion = "0.1.0"\nedition = "2021"\n[dependencies]\ne-core = { path = "../core" }'
put rs/tool/src/lib.rs <<<$'pub fn two() -> u32 { e_core::one() + 1 }\n#[test]\nfn is_two() { assert_eq!(two(), 2) }'
# Blood, with its workspace in a folder
put bl/workspace.blood <<<'Workspace { members: ["base", "top"] }'
put bl/base/package.blood <<<'Package { name: "base" }'
put bl/base/base.blood <<<$'namespace base;\n\npub fn one() -> u64 { 1 }'
put bl/base/base_tests.blood <<<$'namespace base;\n\ntest "one is one" { assert one() == 1 }'
put bl/top/package.blood <<<$'Package {\n    name: "top"\n    deps: [Dep { name: "base" }]\n}'
put bl/top/top.blood <<<$'namespace top;\n\npub fn two() -> u64 { base.one() + 1 }'
put bl/top/top_tests.blood <<<$'namespace top;\n\ntest "two is two" { assert two() == 2 }'
# C#
put net/Shop/Shop.csproj <<<'<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net10.0</TargetFramework></PropertyGroup></Project>'
put net/Shop/IStore.cs <<<$'namespace Shop;\npublic interface IStore { int Count(); }'
put net/Shop/Store.cs <<<$'namespace Shop;\npublic class Store : IStore { public int Count() => 3; }'
put net/Shop/Price.cs <<<$'namespace Shop;\npublic class Price { public int Of() => 5; }'
put net/Shop.Tests/Shop.Tests.csproj <<<'<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net10.0</TargetFramework></PropertyGroup><ItemGroup><PackageReference Include="Microsoft.NET.Test.Sdk" Version="17.11.1" /><PackageReference Include="xunit" Version="2.9.2" /><PackageReference Include="xunit.runner.visualstudio" Version="2.8.2" /><ProjectReference Include="../Shop/Shop.csproj" /></ItemGroup></Project>'
put net/Shop.Tests/StoreTests.cs <<<$'using Shop;\nusing Xunit;\npublic class StoreTests { [Fact] public void Counts() { IStore s = new Store(); Assert.Equal(3, s.Count()); } }'
put net/Shop.Tests/PriceTests.cs <<<$'using Shop;\nusing Xunit;\npublic class PriceTests { [Fact] public void Is() => Assert.Equal(5, new Price().Of()); }'
put notes.md <<<'notes'

(cd web && npm install --silent --no-audit --no-fund)
# A lock that the first run writes would, rightly, make the crates run again.
(cd rs && cargo generate-lockfile --quiet)

fails=0
# The names of what would run, in one line.
would() { "$bin" list | sed -n 's/^  \([^ ]*\)  (.*/\1/p' | sort | tr '\n' ' ' | sed 's/ $//'; }
expect() {
    local got; got=$(would)
    if [ "$got" = "$2" ]; then echo "ok    $1"; else echo "WRONG $1"; echo "  want: $2"; echo "  got:  $got"; fails=$((fails + 1)); fi
}
passes() {
    if "$bin" >"$work.log" 2>&1; then echo "ok    $1"; else echo "WRONG $1"; cat "$work.log"; fails=$((fails + 1)); fi
}

passes "everything passes at first"
expect "nothing to do then" ""
"$bin" graph --check || { echo "WRONG the graph is not up to date"; fails=$((fails + 1)); }

printf '\n// said again\n' >>web/src/add.ts
printf '\n# said again\n' >>api/src/app/tax.py
printf '\n// said again\n' | tee -a svc/lib/lib.go rs/core/src/lib.rs bl/base/base.blood net/Shop/Price.cs >/dev/null
echo more >>notes.md
expect "comments and notes run nothing" ""

echo 'export const more = 1' >>web/src/add.ts
expect "typescript, through an alias" "web/src/twice.test.ts"
printf 'X = 1\n' >>api/src/app/tax.py
expect "python, through a package" "api/tests/test_cart.py web/src/twice.test.ts"
passes "these pass"
expect "and are done" ""

echo 'func Three() int { return 3 }' >>svc/lib/lib.go
expect "go, both packages" "svc/lib svc/use"
echo 'func Four() int { return 4 }' >>svc/use/use.go
passes "go passes"
echo 'func Five() int { return 5 }' >>svc/use/use.go
expect "go, the dependent only" "svc/use"
passes "go passes again"

echo 'pub fn three() -> u32 { 3 }' >>rs/core/src/lib.rs
expect "rust, both crates" "rs/core/src rs/tool/src"
passes "rust passes"
echo 'pub fn four() -> u32 { 4 }' >>rs/tool/src/lib.rs
expect "rust, the dependent only" "rs/tool/src"
passes "rust passes again"

printf 'pub fn three() -> u64 { 3 }\n' >>bl/base/base.blood
expect "blood, a function that nobody else uses" "bl/base"
put bl/base/base.blood <<<$'namespace base;\n\npub fn one() -> u64 { 2 - 1 }\npub fn three() -> u64 { 3 }'
expect "blood, both packages" "bl/base bl/top"
passes "blood passes"
printf 'pub fn four() -> u64 { 4 }\n' >>bl/top/top.blood
expect "blood, the dependent only" "bl/top"
passes "blood passes again"

echo 'public class Coin { }' >>net/Shop/Price.cs
expect "c#, the test of that class" "net/Shop.Tests/PriceTests.cs"
passes "c# passes"
echo '{ "a": 1 }' >settings.json
expect "an unknown file runs everything" "api/tests/test_cart.py api/tests/test_user.py bl/base bl/top net/Shop.Tests/PriceTests.cs net/Shop.Tests/StoreTests.cs rs/core/src rs/tool/src svc/lib svc/use web/src/name.test.ts web/src/twice.test.ts"
rm settings.json
expect "and without it all is as before" ""

# Failures, one for each kind of report
sed -i.bak 's/a + b/a - b/' web/src/add.ts && rm web/src/add.ts.bak
sed -i.bak 's/n \* 2/n * 3/' api/src/app/tax.py && rm api/src/app/tax.py.bak
sed -i.bak 's/=> 3/=> 4/' net/Shop/Store.cs && rm net/Shop/Store.cs.bak
sed -i.bak 's/lib.One() + 1/lib.One() + 2/' svc/use/use.go && rm svc/use/use.go.bak
printf '\nexport const other = 1\n' >>web/src/name.ts
printf '\nY = 1\n' >>api/src/app/user.py
if "$bin" >"$work.log" 2>&1; then echo "WRONG a failure is a failure"; fails=$((fails + 1)); else echo "ok    a failure is a failure"; fi
expect "only what failed runs again" "api/tests/test_cart.py net/Shop.Tests/StoreTests.cs svc/use web/src/twice.test.ts"

# A clone has the graph and need not take any file apart
git add -A && git -c user.name=t -c user.email=t@example.com commit -qm one
git clone -q . "$work.clone"
said=$(cd "$work.clone" && "$bin" list | tail -1); echo "$said"
[[ $said == *' 0 parsed' ]] || { echo "WRONG a clone parses nothing"; fails=$((fails + 1)); }
rm -rf "$work.clone" "$work.log"

[ $fails = 0 ] && echo "all as expected" || { echo "$fails wrong"; exit 1; }
