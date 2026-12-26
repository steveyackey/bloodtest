#!/usr/bin/env bash
# A package with another version runs the tests of who uses it, also when no code changed. .NET with
# its real tools, which takes the network for NuGet; the others by what is picked.
#
#     nix develop -c test/packages.sh [path of bloodtest]
set -euo pipefail

bin=$(realpath "${1:-build/bloodtest}")
work=$(mktemp -d)
work=$(cd "$work" && pwd -P)
trap 'rm -rf "$work"' EXIT
put() { mkdir -p "$(dirname "$1")"; cat >"$1"; }
new() { mkdir "$work/$1"; cd "$work/$1"; git init -q -b main .; }
swap() { sed "s/$2/$3/" "$1" >"$1.new"; if cmp -s "$1" "$1.new"; then echo "swap: nothing to change in $1"; exit 1; fi; mv "$1.new" "$1"; }
fails=0
# expect WHAT ANSWER WANTED
expect() {
    if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "WRONG $1"; echo "      wanted: $3"; echo "      got:    $2"; fails=$((fails + 1)); fi
}

picked() { "$bin" list --e2e --since HEAD | sed -n 's/^  \([^ ]*\)  (.*/\1/p' | sort | xargs; }
ran() { { "$bin" run "$@" 2>&1 || true; } | tail -1; }
commit() { "$bin" graph >/dev/null; git add -A; git -c user.name=a -c user.email=a@a commit -qm x; }
# bump WHAT FILE FROM TO TESTS
bump() { swap "$2" "$3" "$4"; expect "$1" "$(picked)" "$5"; git checkout -q "$2"; }

new dotnet
printf 'bin/\nobj/\n' >.gitignore
sdk='<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net10.0</TargetFramework></PropertyGroup><ItemGroup>'
test='<PackageReference Include="Microsoft.NET.Test.Sdk" /><PackageReference Include="NUnit" /><PackageReference Include="NUnit3TestAdapter" />'
put Directory.Packages.props <<<'<Project><PropertyGroup><ManagePackageVersionsCentrally>true</ManagePackageVersionsCentrally></PropertyGroup><ItemGroup><PackageVersion Include="Bogus" Version="35.6.0" /><PackageVersion Include="Microsoft.NET.Test.Sdk" Version="17.14.0" /><PackageVersion Include="NUnit" Version="4.3.2" /><PackageVersion Include="NUnit3TestAdapter" Version="5.0.0" /></ItemGroup></Project>'
put Lib/Lib.csproj <<<"$sdk<PackageReference Include=\"Bogus\" /></ItemGroup></Project>"
put Lib/Text.cs <<<'public static class Text { public static string Of(object o) => o + new string(new Bogus.Faker().Random.Chars(count: 0)); }'
put Uses.Tests/Uses.Tests.csproj <<<"$sdk$test<ProjectReference Include=\"../Lib/Lib.csproj\" /></ItemGroup></Project>"
put Uses.Tests/TextTests.cs <<<'using NUnit.Framework; public class TextTests { [Test] public void T() => Assert.That(Text.Of(1), Is.EqualTo("1")); }'
put Plain.Tests/Plain.Tests.csproj <<<"$sdk$test</ItemGroup></Project>"
put Plain.Tests/PlainTests.cs <<<'using NUnit.Framework; public class PlainTests { [Test] public void T() => Assert.Pass(); }'
commit
expect "all pass" "$(ran)" "2 passed, 0 failed, 0 unchanged"
swap Directory.Packages.props 35.6.0 35.6.1
expect "a central version is for all" "$(picked)" "Plain.Tests/PlainTests.cs Uses.Tests/TextTests.cs"
said=$("$bin" run 2>&1 || true)
expect "a library's new package runs who uses it" "$(grep -c 'Uses.Tests/TextTests.cs' <<<"$said")" 1
expect "though no code changed" "$(tail -1 <<<"$said")" "2 passed, 0 failed, 0 unchanged"
expect "and then nothing" "$(ran | cut -d';' -f1)" "0 to run, 2 unchanged"

new others
printf 'node_modules/\n' >.gitignore
put web/package.json <<<'{"name":"web","dependencies":{"dayjs":"1.11.0"},"devDependencies":{"vitest":"3","@playwright/test":"1"}}'
put web/package-lock.json <<<'{"packages":{"node_modules/dayjs":{"version":"1.11.0"}}}'
put web/a.test.ts <<<'import dayjs from "dayjs"; import { test } from "vitest"; test("a", () => { dayjs() })'
put web/playwright.config.ts <<<'export default { testDir: "e2e", webServer: { command: "dotnet run --project ../api" } }'
put web/e2e/home.spec.ts <<<'import { test } from "@playwright/test"; test("a", async ({ page }) => { await page.goto("/") })'
put api/Api.csproj <<<'<Project Sdk="Microsoft.NET.Sdk.Web"><PropertyGroup><TargetFramework>net10.0</TargetFramework></PropertyGroup><ItemGroup><PackageReference Include="Scrutor" Version="5.0.1" /></ItemGroup></Project>'
put api/Program.cs <<<'WebApplication.CreateBuilder(args).Build().Run();'
put py/pyproject.toml <<<$'[project]\nname = "p"\nversion = "0"\ndependencies = ["idna==3.6"]'
put py/uv.lock <<<$'[[package]]\nname = "idna"\nversion = "3.6"'
put py/test_a.py <<<$'import idna\n\ndef test_a():\n    pass'
put go/go.mod <<<$'module ex.com/g\n\ngo 1.21\n\nrequire golang.org/x/text v0.14.0'
put go/go.sum <<<'golang.org/x/text v0.14.0 h1:a='
put go/a_test.go <<<$'package g\n\nimport "testing"\n\nfunc TestA(t *testing.T) {}'
put rs/Cargo.toml <<<$'[package]\nname = "r"\nversion = "0.1.0"\n\n[dependencies]\nitoa = "1.0.1"'
put rs/Cargo.lock <<<$'[[package]]\nname = "itoa"\nversion = "1.0.1"'
put rs/src/lib.rs <<<$'#[test]\nfn a() {}'
commit
web="web/a.test.ts web/e2e/home.spec.ts"
bump "npm: a version in package.json" web/package.json 1.11.0 1.11.9 "$web"
bump "npm: one of the lock file alone" web/package-lock.json 1.11.0 1.11.9 "$web"
bump "nuget: a browser test in front of who uses it" api/Api.csproj 5.0.1 5.0.2 web/e2e/home.spec.ts
bump "python: pyproject.toml" py/pyproject.toml 3.6 3.7 py/test_a.py
bump "python: uv.lock" py/uv.lock 3.6 3.7 py/test_a.py
bump "go: go.mod" go/go.mod v0.14.0 v0.15.0 go
bump "go: go.sum" go/go.sum v0.14.0 v0.15.0 go
bump "rust: Cargo.toml" rs/Cargo.toml 1.0.1 1.0.9 rs/src
bump "rust: Cargo.lock" rs/Cargo.lock 1.0.1 1.0.9 rs/src
for lock in pnpm-lock.yaml yarn.lock bun.lock npm-shrinkwrap.json; do
    git mv web/package-lock.json "web/$lock"; commit
    got=" $(swap "web/$lock" 1.11.0 1.11.9; picked) "
    for t in $web; do case "$got" in *" $t "*) ;; *) expect "$lock picks $t" "$got" "$t" ;; esac; done
    git checkout -q .; git mv "web/$lock" web/package-lock.json; commit
done

[ $fails = 0 ] && echo "all as expected" || { echo "$fails wrong"; exit 1; }
