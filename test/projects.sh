#!/usr/bin/env bash
# Which projects of .NET can see each other, what reflection finds, and that nothing is missed: each
# break is run with what was picked and with all there is. Takes the network for NuGet.
#
#     nix develop -c test/projects.sh [path of bloodtest]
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

new shop
put .gitignore <<<$'bin/\nobj/\n'
put Core/Core.csproj <<<'<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net10.0</TargetFramework><ImplicitUsings>enable</ImplicitUsings></PropertyGroup><ItemGroup></ItemGroup></Project>'
put Infra/Infra.csproj <<<'<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net10.0</TargetFramework><ImplicitUsings>enable</ImplicitUsings></PropertyGroup><ItemGroup><ProjectReference Include="../Core/Core.csproj" /><Compile Include="../shared/*.cs" /></ItemGroup></Project>'
put Kit/Kit.csproj <<<'<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net10.0</TargetFramework><ImplicitUsings>enable</ImplicitUsings></PropertyGroup><ItemGroup><PackageReference Include="NUnit" Version="4.3.2" /><ProjectReference Include="../Core/Core.csproj" /></ItemGroup></Project>'
put A.Tests/A.Tests.csproj <<<'<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net10.0</TargetFramework><ImplicitUsings>enable</ImplicitUsings></PropertyGroup><ItemGroup><PackageReference Include="Microsoft.NET.Test.Sdk" Version="17.14.0" /><PackageReference Include="NUnit" Version="4.3.2" /><PackageReference Include="NUnit3TestAdapter" Version="5.0.0" /><ProjectReference Include="../Infra/Infra.csproj" /><ProjectReference Include="../Kit/Kit.csproj" /></ItemGroup></Project>'
put B.Tests/B.Tests.csproj <<<'<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net10.0</TargetFramework><ImplicitUsings>enable</ImplicitUsings></PropertyGroup><ItemGroup><PackageReference Include="Microsoft.NET.Test.Sdk" Version="17.14.0" /><PackageReference Include="NUnit" Version="4.3.2" /><PackageReference Include="NUnit3TestAdapter" Version="5.0.0" /><ProjectReference Include="../Core/Core.csproj" /></ItemGroup></Project>'
put shared/Rate.cs <<<'namespace Shared; public static class Rate { public static int Of() => 7; }'
put samples/Greeting.cs <<<'namespace Core; public class Greeting { public int N => 100; }'
put Core/IStore.cs <<<'namespace Core; public interface IStore { int Get(); }'
put Core/IPart.cs <<<'namespace Core; public interface IPart { int Size(); }'
put Core/Greeting.cs <<<'namespace Core; public class Greeting { public int N => 11; }'
put Core/PartOne.cs <<<'namespace Core; public class PartOne : IPart { public int Size() => 21; }'
put Core/Scan.cs <<<$'namespace Core; using System.Reflection;\npublic static class Scan {\n public static int Own() => typeof(Scan).Assembly.GetTypes().Where(t => t.IsClass && typeof(IPart).IsAssignableFrom(t)).Sum(t => ((IPart)Activator.CreateInstance(t)!).Size());\n}'
put Core/ScanOf.cs <<<$'namespace Core;\npublic static class ScanOf {\n public static int Sum<T>() => typeof(T).Assembly.GetTypes().Where(t => t.IsClass && typeof(IPart).IsAssignableFrom(t)).Sum(t => ((IPart)Activator.CreateInstance(t)!).Size());\n}'
put Core/ScanIn.cs <<<$'namespace Core; using System.Reflection;\npublic static class ScanIn {\n public static int Sum(Assembly a) => a.GetTypes().Where(t => t.IsClass && typeof(IPart).IsAssignableFrom(t)).Sum(t => ((IPart)Activator.CreateInstance(t)!).Size());\n}'
put Core/ScanAll.cs <<<$'namespace Core; using System.Reflection;\npublic static class ScanAll {\n public static int Named(string n) => AppDomain.CurrentDomain.GetAssemblies().SelectMany(a => { try { return a.GetTypes(); } catch { return []; } }).Where(t => t.Name == n).Sum(t => ((IPart)Activator.CreateInstance(t)!).Size());\n}'
put Core/Total.cs <<<'namespace Core; public class Total(IStore s) { public int Of() => s.Get() + 1; }'
put Core/More.cs <<<'namespace Core; public static class More { public static int Twice(this Greeting g) => g.N * 2; public static int Both(this (int, int) p) => p.Item1 + p.Item2 + 3; }'
put Infra/Store.cs <<<'namespace Infra; using Core; public class Store : IStore { public int Get() => 31 + Shared.Rate.Of(); }'
put Infra/Reg.cs <<<'namespace Infra; using Core; public static class Reg { public static IStore Make() => (IStore)Activator.CreateInstance(typeof(Reg).Assembly.GetTypes().First(t => t.IsClass && typeof(IStore).IsAssignableFrom(t)))!; }'
put Kit/KitBase.cs <<<$'namespace Kit; using NUnit.Framework; using Core;\npublic abstract class KitBase {\n protected abstract int Want { get; }\n protected int Seen() => ScanIn.Sum(GetType().Assembly);\n [Test] public void Shared() => Assert.That(new Greeting().N + Want, Is.EqualTo(16));\n}'
put Kit/Info.cs <<<'namespace Kit; public static class Info { public static string Name => typeof(Info).Assembly.GetName().Name!; public static int V() => 4; }'
put A.Tests/StoreTests.cs <<<$'using NUnit.Framework; using Core;\npublic class StoreTests { [Test] public void T() => Assert.That(new Total(Infra.Reg.Make()).Of(), Is.EqualTo(39)); }'
put A.Tests/FakeTests.cs <<<$'using NUnit.Framework; using Core;\npublic class FakePart : IPart { public int Size() => 5; }\npublic class Marker { }\npublic class FakeTests { [Test] public void T() => Assert.That(new FakePart().Size(), Is.EqualTo(5)); }'
put A.Tests/GenericScanTests.cs <<<$'using NUnit.Framework; using Core;\npublic class GenericScanTests { [Test] public void T() => Assert.That(ScanOf.Sum<GenericScanTests>(), Is.EqualTo(5)); }'
put A.Tests/HandedScanTests.cs <<<$'using NUnit.Framework; using Core;\npublic class HandedScanTests { [Test] public void T() => Assert.That(ScanIn.Sum(typeof(HandedScanTests).Assembly), Is.EqualTo(5)); }'
put A.Tests/AllScanTests.cs <<<$'using NUnit.Framework; using Core;\npublic class AllScanTests { [Test] public void T() => Assert.That(ScanAll.Named("Fake" + "Part"), Is.EqualTo(5)); }'
put A.Tests/OwnScanTests.cs <<<$'using NUnit.Framework; using Core;\npublic class OwnScanTests { [Test] public void T() => Assert.That(Scan.Own(), Is.EqualTo(21)); }'
put A.Tests/OneKitTests.cs <<<$'using NUnit.Framework;\npublic class OneKitTests : Kit.KitBase { protected override int Want => 5; [Test] public void T() => Assert.That(Seen(), Is.EqualTo(5)); }'
put A.Tests/TwoKitTests.cs <<<$'using NUnit.Framework;\npublic class TwoKitTests : Kit.KitBase { protected override int Want => 5; [Test] public void T() => Assert.That(Kit.Info.V() + Kit.Info.Name.Length, Is.EqualTo(7)); }'
put A.Tests/TempTests.cs <<<$'using NUnit.Framework;\npublic class TempTests { [Test] public void T() { var d = Directory.CreateTempSubdirectory("nasty").FullName; File.WriteAllText(Path.Combine(d, "a"), "1"); Assert.That(Directory.GetFiles(d).Length, Is.EqualTo(new Core.Greeting().N - 10)); } }'
put B.Tests/GreetTests.cs <<<$'using Core;\npublic class GreetTests { [global::NUnit.Framework.Test] public void T() => global::NUnit.Framework.Assert.That(new Greeting().Twice() + (1, 2).Both(), global::NUnit.Framework.Is.EqualTo(28)); }'
put B.Tests/ThisTests.cs <<<$'using NUnit.Framework;\npublic class ThisTests { int F(ThisTests o) => 1; [Test] public void T() => Assert.That(F(this), Is.EqualTo(1)); }'
# Finds the types of Core alone; Greeting is also the name of a class that is not compiled.
put A.Tests/ShapeTests.cs <<<$'using NUnit.Framework; using Core;\npublic class ShapeTests { [Test] public void T() => Assert.That(typeof(Greeting).Assembly.GetTypes().Where(t => t.IsClass && typeof(IPart).IsAssignableFrom(t)).Sum(t => ((IPart)Activator.CreateInstance(t)!).Size()), Is.EqualTo(21)); }'
# By another name, so it is this project after all.
put A.Tests/AliasTests.cs <<<$'using NUnit.Framework; using Core; using Greeting = Marker;\npublic class AliasTests { [Test] public void T() => Assert.That(typeof(Greeting).Assembly.GetTypes().Where(t => t.IsClass && typeof(IPart).IsAssignableFrom(t)).Sum(t => ((IPart)Activator.CreateInstance(t)!).Size()), Is.EqualTo(5)); }'
# Bases without tests, one on the other.
put B.Tests/DbBase.cs <<<'public abstract class DbBase { protected int One => 1; }'
put B.Tests/ChatBase.cs <<<'public abstract class ChatBase : DbBase { protected Fake Fake => new(); protected int Ten => 10; }'
put B.Tests/ChatTests.cs <<<$'using NUnit.Framework;\npublic class ChatTests : ChatBase { [Test] public void T() => Assert.That(Fake.N + Ten + One, Is.EqualTo(13)); }\npublic class Fake { public int N => 2; }'
put B.Tests/UserTests.cs <<<$'using NUnit.Framework;\npublic class UserTests : DbBase { [Test] public void T() => Assert.That(One, Is.EqualTo(1)); }'
"$bin" graph >/dev/null
git add -A
git -c user.name=a -c user.email=a@a commit -qm x

picked() { "$bin" list --since HEAD | sed -n 's/^  \([^ ]*\)\.cs  (.*/\1/p' | sed 's/.*\///' | xargs; }
failed() { { "$bin" run "$@" 2>&1 || true; } | sed -n 's/.* \([0-9]*\) failed.*/\1/p' | tail -1; }
expect "all pass" "$(failed)" 0

# breaks FILE FROM TO TESTS: these are picked at least, and no others fail in a run of all.
breaks() {
    swap "$1" "$2" "$3"
    local got t
    got=" $(picked) "
    for t in $4; do case "$got" in *" $t "*) ;; *) expect "$1 picks $t" "$got" "$t" ;; esac; done
    local some
    some=$(failed)
    expect "$1: what fails had been picked" "$some" "$(failed --all)"
    expect "$1: and it does fail" "$([ "$some" -gt 0 ] && echo yes)" yes
    git checkout -q "$1"
}
breaks A.Tests/FakeTests.cs 'Size() => 5' 'Size() => 6' "FakeTests AllScanTests GenericScanTests HandedScanTests OneKitTests AliasTests"
breaks Core/PartOne.cs 21 22 "OwnScanTests ShapeTests"
breaks B.Tests/DbBase.cs '=> 1' '=> 3' "ChatTests UserTests"
breaks B.Tests/ChatBase.cs 10 11 ChatTests
breaks Infra/Store.cs 31 32 StoreTests
breaks shared/Rate.cs 7 8 StoreTests
breaks Core/Greeting.cs 11 12 "GreetTests TempTests"
breaks Core/More.cs 'Item2 + 3' 'Item2 + 4' GreetTests
breaks Kit/Info.cs 4 5 TwoKitTests

expect "all pass again" "$(failed)" 0

# only FILE FROM TO TESTS: exactly these are picked.
only() {
    swap "$1" "$2" "$3"
    expect "$1 picks no more than it must" "$(picked)" "$4"
    git checkout -q "$1"
}
only samples/Greeting.cs 100 101 ""
only B.Tests/ThisTests.cs '=> 1' '=> 2' ThisTests
only B.Tests/GreetTests.cs 28 29 GreetTests
only B.Tests/ChatTests.cs '=> 2' '=> 3' ChatTests
only B.Tests/ChatBase.cs 10 11 ChatTests
swap A.Tests/FakeTests.cs 'Size() => 5' 'Size() => 6'
expect "reflection on Core does not find the classes of a test" "$(picked | tr ' ' '\n' | grep -c ShapeTests || true)" 0
git checkout -q A.Tests/FakeTests.cs
echo more >README.md
git add README.md
expect "a listed temporary folder is not the repository" "$(picked)" ""

# A folder that is found from the root, words that look like code, and names of projects as data.
echo x >Shop.sln
put docs/api/a.md <<<one
put web/b.ts <<<'export const b = 1'
put B.Tests/DocsTests.cs <<'X'
using NUnit.Framework;
public class DocsTests {
    static string Root() {
        var dir = new DirectoryInfo(AppContext.BaseDirectory);
        while (dir is not null && !File.Exists(Path.Combine(dir.FullName, "Shop.sln"))) dir = dir.Parent;
        return dir!.FullName;
    }
    [Test] public void T() { foreach (var f in Directory.GetFiles(Path.Combine(Root(), "docs", "api"))) Assert.That(File.ReadAllText(f), Does.StartWith("one")); }
}
X
put B.Tests/WordsTests.cs <<<'using NUnit.Framework; public class WordsTests { [Test] public void T() { var s = "each big class fitted, so all is well"; Assert.That(s, Is.Not.Empty); } }'
put B.Tests/NamesTests.cs <<<'using NUnit.Framework; using Core; public class NamesTests { [Test] public void T() { var s = $"src/P{1}/P{1}.csproj"; Assert.That(new Greeting(), Is.Not.EqualTo(s)); } }'
"$bin" graph >/dev/null
git add -A
git -c user.name=a -c user.email=a@a commit -qm y
expect "all pass with them" "$(failed)" 0
only web/b.ts 1 2 ""
only B.Tests/WordsTests.cs Not.Empty Not.Null WordsTests
only samples/Greeting.cs 100 101 ""
breaks docs/api/a.md one two DocsTests

[ $fails = 0 ] && echo "all as expected" || { echo "$fails wrong"; exit 1; }
