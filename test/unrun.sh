#!/usr/bin/env bash
# Tests that a tool was given and did not run, which files are tests at all, and of what kind they
# are, with the real tools. Takes the network for npm and NuGet.
#
#     nix develop -c test/unrun.sh [path of bloodtest]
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
last() { "$bin" "$@" 2>&1 | tail -1; }
names() { "$bin" list --all "$@" 2>&1 | sed -n 's/^  \([^ ]*\)  (.*/\1/p' | xargs; }

new vitest
put .gitignore <<<node_modules
put package.json <<<'{"name":"a","type":"module","scripts":{"test":"vitest run"},"devDependencies":{"vitest":"3"}}'
put vitest.config.ts <<<'export default { test: { include: ["test/**/*.test.ts"] } }'
put test/a.test.ts <<<'import { test } from "vitest"; test("a", () => {})'
put test/skipped.test.ts <<<'import { test } from "vitest"; test.skip("s", () => {})'
put fixtures/b.test.ts <<<'import { test } from "vitest"; test("b", () => { throw new Error("no") })'
npm install --silent --no-audit --no-fund >/dev/null 2>&1
expect "vitest: include says which files are tests" "$(names)" "test/a.test.ts test/skipped.test.ts"
expect "a file with all tests skipped has not passed" "$(last run)" "1 passed, 0 failed, 1 ran no test, 0 unchanged"
expect "and is not tried again" "$(last run | cut -d';' -f1)" "0 to run, 2 unchanged (1 of them ran no test)"
swap test/skipped.test.ts 'test.skip("s", () => {})' 'test("s", () => { throw new Error("no") })'
expect "until it changes" "$(last run)" "0 passed, 1 failed, 1 unchanged"
put vitest.config.ts <<<'export default { test: { exclude: ["fixtures/**", "test/s*"] } }'
expect "vitest: exclude takes files off" "$(names)" "test/a.test.ts"
# What cannot be read leaves the usual names, and Vitest has the last word.
put vitest.config.ts <<<'const only = ["test/a.test.ts"]; export default { test: { include: only } }'
expect "vitest: settings that cannot be read" "$(names)" "fixtures/b.test.ts test/a.test.ts test/skipped.test.ts"
expect "a file that Vitest leaves out has not passed" "$(last run --all)" "1 passed, 0 failed, 2 ran no test, 0 unchanged"
expect "not alone either" "$(last run --all fixtures)" "0 passed, 0 failed, 1 ran no test, 0 unchanged"

new go
put go.mod <<<$'module ex.com/g\n\ngo 1.21'
put a/a.go <<<'package a'
put a/a_test.go <<<$'//go:build integration\n\npackage a\n\nimport "testing"\n\nfunc TestA(t *testing.T) { t.Fatal("no") }'
put b/b_test.go <<<$'package b\n\nimport "testing"\n\nfunc TestB(t *testing.T) {}'
expect "go: tests behind a tag have not passed" "$(last run)" "1 passed, 0 failed, 1 ran no test, 0 unchanged"

new py
put pyproject.toml <<<$'[project]\nname = "p"\nversion = "0"'
put test_a.py <<<$'def test_a():\n    pass'
put test_skip.py <<<$'import pytest\n\n@pytest.mark.skip\ndef test_s():\n    assert False'
put test_xfail.py <<<$'import pytest\n\n@pytest.mark.xfail\ndef test_x():\n    assert False'
put test_home.py <<<$'from playwright.sync_api import Page\n\ndef test_home(page: Page):\n    page.goto("/")'
expect "pytest: a browser test waits until it is asked for" "$("$bin" list --all | grep -c -- 'not run without --e2e')" 1
expect "and is of the kind e2e" "$(names --only e2e)" "test_home.py"
expect "pytest: skipped has not passed, failed as expected has" "$(last run)" "2 passed, 0 failed, 1 ran no test, 0 unchanged"

new tla
put .gitignore <<<states/
put Counter.tla <<<$'---- MODULE Counter ----\nEXTENDS Naturals\nCONSTANT Limit\nVARIABLE x\nInit == x = 0\nNext == x < Limit /\\ x\' = x + 1\nSmall == x <= 3\n===='
put MC_Counter.tla <<<$'---- MODULE MC_Counter ----\nEXTENDS Counter\nMCLimit == 3\n===='
put Counter_Small.cfg <<<$'INIT Init\nNEXT Next\nINVARIANT Small\nCHECK_DEADLOCK FALSE\nCONSTANTS Limit <- MCLimit'
expect "tla+: a configuration finds the model that defines its names" "$(last run)" "1 passed, 0 failed, 0 unchanged"
swap MC_Counter.tla 'MCLimit == 3' 'MCLimit == 4'
expect "and depends on it" "$(last run)" "0 passed, 1 failed, 0 unchanged"

new net
put .gitignore <<<$'bin/\nobj/'
lib='<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net10.0</TargetFramework></PropertyGroup></Project>'
tests='<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net10.0</TargetFramework></PropertyGroup><ItemGroup><PackageReference Include="Microsoft.NET.Test.Sdk" Version="17.14.0" /><PackageReference Include="NUnit" Version="4.3.2" /><PackageReference Include="NUnit3TestAdapter" Version="5.0.0" /><ProjectReference Include="../Lib/Lib.csproj" /></ItemGroup></Project>'
put Lib/Lib.csproj <<<"$lib"
put Unit.Tests/Unit.Tests.csproj <<<"$tests"
put Integration.Tests/Integration.Tests.csproj <<<"$tests"
put Lib/Order.cs <<<'namespace Lib; public class Order { public int N => 1; public string S(string[] x) => $"{string.Join(", ", x)}"; }'
put Lib/Finder.cs <<<'namespace Lib; public class Finder { public bool Is(string s) => s.EndsWith(".csproj"); }'
put Unit.Tests/OrderTests.cs <<<'using NUnit.Framework; public class OrderTests { [Category("x"), Test] public void Is1() => Assert.That(new Lib.Order().N, Is.EqualTo(1)); }'
put Unit.Tests/FinderTests.cs <<<'using NUnit.Framework; public class FinderTests { [NUnit.Framework.Test] public void Finds() => Assert.That(new Lib.Finder().Is("a.csproj")); }'
put Unit.Tests/SlowTests.cs <<<'using NUnit.Framework; [Explicit] public class SlowTests { [Test] public void A() => Assert.Fail("no"); }'
put Unit.Tests/BaseTests.cs <<<'using NUnit.Framework; public abstract class BaseTests { [Test] public void A() { } }'
put Unit.Tests/SubTests.cs <<<'public class SubTests : BaseTests { }'
put Integration.Tests/Order.cs <<<'using NUnit.Framework; public class OtherTests { class Order { } [Test] public void T() { var o = new Order(); } }'
expect "nunit: every form of the attribute, and a unit test is one" "$(names --only unit)" "Unit.Tests/BaseTests.cs Unit.Tests/FinderTests.cs Unit.Tests/OrderTests.cs Unit.Tests/SlowTests.cs Unit.Tests/SubTests.cs"
expect "nunit: [Explicit] and an abstract class have not passed" "$(last run Unit.Tests)" "3 passed, 0 failed, 2 ran no test, 0 unchanged"
echo '// a comment' >>Lib/Order.cs
echo '// a comment' >>Integration.Tests/Order.cs
swap Integration.Tests/Order.cs 'class Order { }' 'class Order { int x; }'
expect "comments and classes of other projects do not matter" "$(last list Unit.Tests | cut -d';' -f1)" "0 to run, 5 unchanged (2 of them ran no test)"
swap Lib/Order.cs 'N => 1' 'N => 2'
expect "what a test covers does" "$(last run Unit.Tests)" "0 passed, 1 failed, 4 unchanged (2 of them ran no test)"
put Unit.Tests/Pg.cs <<<'using Testcontainers.PostgreSql; using NUnit.Framework; public class Pg { [Test] public void T() { var c = new PostgreSqlBuilder().Build(); } }'
put Unit.Tests/Home.cs <<<'using Microsoft.Playwright.NUnit; using NUnit.Framework; public class Home : PageTest { [Test] public async System.Threading.Tasks.Task T() => await Page.GotoAsync("/"); }'
expect "containers are for integration tests" "$(names --only integration Unit.Tests)" "Unit.Tests/Pg.cs"
expect "and a browser for e2e" "$(names --only e2e)" "Unit.Tests/Home.cs"

[ $fails = 0 ] && echo "all as expected" || { echo "$fails wrong"; exit 1; }
