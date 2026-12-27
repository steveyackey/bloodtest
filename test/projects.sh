#!/usr/bin/env bash
# Which projects of .NET can see each other, what reflection finds, and that nothing is missed: each
# break is run with what was picked and with all there is. Takes the network for NuGet.
#
#     nix develop -c test/projects.sh [path of bloodtest [solution...]]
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

picked() { "$bin" list --since HEAD | sed -n 's/^  \([^ ]*\)\.cs  (.*/\1/p' | sed 's/.*\///' | xargs; }
failed() { { "$bin" run "$@" 2>&1 || true; } | sed -n 's/.* \([0-9]*\) failed.*/\1/p' | tail -1; }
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
# only FILE FROM TO TESTS: exactly these are picked.
only() {
    swap "$1" "$2" "$3"
    expect "$1 picks no more than it must" "$(picked)" "$4"
    git checkout -q "$1"
}
props='<TargetFramework>net10.0</TargetFramework><ImplicitUsings>enable</ImplicitUsings>'
lib() { echo "<Project Sdk=\"Microsoft.NET.Sdk$1\"><PropertyGroup>$props</PropertyGroup><ItemGroup>$2</ItemGroup></Project>"; }
nunit='<PackageReference Include="Microsoft.NET.Test.Sdk" Version="17.14.0" /><PackageReference Include="NUnit" Version="4.3.2" /><PackageReference Include="NUnit3TestAdapter" Version="5.0.0" />'

shop() {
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

expect "all pass" "$(failed)" 0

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
}

# Tests that start an app, and code that is reached by a name that is easy to misread.
host() {
new host
put .gitignore <<<$'bin/\nobj/\n'
put Web/Web.csproj <<<"<Project Sdk=\"Microsoft.NET.Sdk.Web\"><PropertyGroup>$props</PropertyGroup></Project>"
put Kit/Kit.csproj <<<"<Project Sdk=\"Microsoft.NET.Sdk\"><PropertyGroup>$props</PropertyGroup><ItemGroup><PackageReference Include=\"Microsoft.AspNetCore.Mvc.Testing\" Version=\"10.0.0\" /></ItemGroup></Project>"
put N.Tests/N.Tests.csproj <<<"<Project Sdk=\"Microsoft.NET.Sdk\"><PropertyGroup>$props</PropertyGroup><ItemGroup><PackageReference Include=\"Microsoft.NET.Test.Sdk\" Version=\"17.14.0\" /><PackageReference Include=\"NUnit\" Version=\"4.3.2\" /><PackageReference Include=\"NUnit3TestAdapter\" Version=\"5.0.0\" /><PackageReference Include=\"Microsoft.AspNetCore.Mvc.Testing\" Version=\"10.0.0\" /><ProjectReference Include=\"../Web/Web.csproj\" /><ProjectReference Include=\"../Kit/Kit.csproj\" /></ItemGroup></Project>"
put X.Tests/X.Tests.csproj <<<"<Project Sdk=\"Microsoft.NET.Sdk\"><PropertyGroup>$props</PropertyGroup><ItemGroup><PackageReference Include=\"Microsoft.NET.Test.Sdk\" Version=\"17.14.0\" /><PackageReference Include=\"xunit\" Version=\"2.9.3\" /><PackageReference Include=\"xunit.runner.visualstudio\" Version=\"3.1.0\" /><PackageReference Include=\"Xunit.DependencyInjection\" Version=\"9.9.1\" /><ProjectReference Include=\"../Web/Web.csproj\" /></ItemGroup></Project>"
put Web/Marker.cs <<<'namespace Web; public class Marker { }'
put Web/Routes.cs <<<'namespace Web; public static class Routes { public static WebApplication MapHello(this WebApplication app) { app.MapGet("/", () => "hello"); return app; } }'
put Web/Program.cs <<<'using Web; var app = WebApplication.CreateBuilder(args).Build(); app.MapHello(); app.Run();'
put Web/IClock.cs <<<'namespace Web; public interface IClock { int Now { get; } }'
put Web/Shop.cs <<<'namespace Web; public class Shop(IClock c) { public int Open => c.Now; }'
put Web/Order.cs <<<'namespace Web; public class Order { public int N => 1; }'
put Web/OrderText.cs <<<'namespace Web; public static class OrderText { public static Task<Marker?> Later(this Order o) => null!; public static int Twice([System.Diagnostics.CodeAnalysis.NotNull] this Order o) => 2 * o.N; }'
put Web/OrderParts.cs <<<'namespace Web; public static class OrderParts { public static void Deconstruct(this Order o, out int a, out int b) { a = 5; b = 6; } }'
put Web/Pick.cs <<<'namespace Web; public delegate List<int> Pick(int n = 1); public delegate (int, int) Pair(int n = 7);'
put Kit/Host.cs <<<'namespace Kit; public class Host<T> : Microsoft.AspNetCore.Mvc.Testing.WebApplicationFactory<T> where T : class { }'
put N.Tests/AppTests.cs <<<$'using NUnit.Framework; using Microsoft.AspNetCore.Mvc.Testing;\npublic class AppTests { [Test] public async Task T() { using var f = new WebApplicationFactory<Web.Marker>(); Assert.That(await f.CreateClient().GetStringAsync("/"), Is.EqualTo("hello")); } }'
put N.Tests/KitTests.cs <<<$'using NUnit.Framework;\npublic class KitTests { [Test] public async Task T() { using var f = new Kit.Host<Web.Marker>(); Assert.That(await f.CreateClient().GetStringAsync("/"), Is.EqualTo("hello")); } }'
put N.Tests/TwiceTests.cs <<<$'using NUnit.Framework; using Web;\npublic class TwiceTests { [Test] public void T() => Assert.That(new Order().Twice(), Is.EqualTo(2)); }'
put N.Tests/PartsTests.cs <<<$'using NUnit.Framework; using Web;\npublic class PartsTests { [Test] public void T() { var (a, b) = new Order(); Assert.That(a + b, Is.EqualTo(11)); } }'
put N.Tests/PickTests.cs <<<$'using NUnit.Framework; using Web;\npublic class PickTests { [Test] public void T() { Pick p = n => [n]; Assert.That(p(), Has.Member(1)); } }'
put N.Tests/PairTests.cs <<<$'using NUnit.Framework; using Web;\npublic class PairTests { [Test] public void T() { Pair p = n => (n, n); Assert.That(p().Item1, Is.EqualTo(7)); } }'
put N.Tests/ListTests.cs <<<$'using NUnit.Framework;\npublic class ListTests { [Test] public async Task T() { await Task.Yield(); Assert.That(new List<int>(), Is.Empty); } }'
put N.Tests/KindTests.cs <<<$'using NUnit.Framework;\npublic class KindTests { private enum Kind { One = 1 } [Test] public void T() => Assert.That((int)Kind.One, Is.EqualTo(1)); }'
put N.Tests/DateTests.cs <<<$'using NUnit.Framework;\npublic class DateTests { [Test] public void T() => Assert.That(DateTime.UtcNow.Kind, Is.EqualTo(DateTimeKind.Utc)); }'
put N.Tests/OnlyTests.cs <<<$'using NUnit.Framework;\npublic class OnlyData { public int N => 1; }\nfile class OnlyTests { [Test] public void T() => Assert.That(new OnlyData().N, Is.EqualTo(1)); }'
put N.Tests/StandIn.cs <<<'public class StandIn : Web.IClock { public int Now => 2; }'
put N.Tests/ShopTests.cs <<<$'using NUnit.Framework; using Web;\npublic class ShopTests { class Two : IClock { public int Now => 2; } [Test] public void T() => Assert.That(new Shop(new Two()).Open, Is.EqualTo(2)); }'
put X.Tests/Fake.cs <<<'public class Fake : Web.IClock { public int Now => 3; }'
put X.Tests/Startup.cs <<<$'using Microsoft.Extensions.DependencyInjection;\npublic class Startup { public void ConfigureServices(IServiceCollection s) { s.AddSingleton<Web.IClock, Fake>(); s.AddTransient<Web.Shop>(); } }'
put X.Tests/GivenTests.cs <<<$'using Xunit;\npublic class GivenTests(Web.Shop s) { [Fact] public void T() => Assert.Equal(3, s.Open); }'
"$bin" graph >/dev/null
git add -A
git -c user.name=a -c user.email=a@a commit -qm x
expect "all pass" "$(failed)" 0
breaks Web/Program.cs 'app.MapHello();' '' "AppTests KitTests"
breaks Web/Routes.cs '"hello"' '"bye"' "AppTests KitTests"
breaks Web/OrderText.cs '2 \*' '3 *' TwiceTests
breaks Web/OrderParts.cs 'a = 5' 'a = 6' PartsTests
breaks Web/Pick.cs 'n = 1' 'n = 2' PickTests
breaks Web/Pick.cs 'n = 7' 'n = 8' PairTests
breaks N.Tests/OnlyTests.cs 'N => 1' 'N => 2' OnlyTests
breaks X.Tests/Fake.cs '3' '4' GivenTests
expect "all pass again" "$(failed)" 0
only Web/Pick.cs 'n = 1' 'n = 3' "PairTests PickTests"
only N.Tests/KindTests.cs 'One = 1' 'One = 1, Two = 2' KindTests
only N.Tests/StandIn.cs '2' '4' ""
}

# Pages and resources, sentences in strings, a set-up that no project has, tests that look for types, and
# tests of a browser whose base is elsewhere.
pages() {
new pages
put .gitignore <<<$'bin/\nobj/\n'
put Lib/Lib.csproj <<<"$(lib "" "")"
put Lib/Saver.cs <<<'namespace Lib; public class Saver { public string Say(int id) => $"Saving order record for {id}"; }'
put Lib/Price.cs <<<'namespace Lib; public class Price { public int N => 1; }'
put Lib/Finder.cs <<<'namespace Lib; public class Finder { public int Of<T>() => typeof(T).Assembly.GetTypes().Count(t => t.Name.EndsWith("Mark")); }'
put Parts/Parts.csproj <<<"$(lib .Razor '<FrameworkReference Include="Microsoft.AspNetCore.App" />')"
put Parts/Part.cs <<<'namespace Parts; public class Part { }'
put Parts/Widget.razor <<<'<b>widget</b>'
put Web/Web.csproj <<<"$(lib .Web '<ProjectReference Include="../Parts/Parts.csproj" />')"
put Web/Program.cs <<<'var app = WebApplication.CreateBuilder(args).Build(); app.Run();'
put Web/Mark.cs <<<'namespace Web; public class Mark { }'
put Web/Counter.razor <<<'<p>count @Fmt.Money(1)</p>'
put Web/Fmt.cs <<<'namespace Web; public static class Fmt { public static string Money(int n) => "$" + n; }'
put Web/Shell.razor <<<$'@using Parts\n<Widget />'
put Web/Words.resx <<<'<root><resheader name="resmimetype"><value>text/microsoft-resx</value></resheader><resheader name="version"><value>2.0</value></resheader><resheader name="reader"><value>System.Resources.ResXResourceReader, System.Windows.Forms</value></resheader><resheader name="writer"><value>System.Resources.ResXResourceWriter, System.Windows.Forms</value></resheader><data name="Hi"><value>hello</value></data></root>'
put Help/Help.csproj <<<"$(lib "" '<PackageReference Include="Microsoft.Playwright" Version="1.51.0" />')"
put Help/Pages.cs <<<'namespace Help; public class Pages { protected Microsoft.Playwright.IPage? Page; }'
put Mid/Mid.csproj <<<"$(lib "" '<ProjectReference Include="../Help/Help.csproj" />')"
put Mid/ShopPages.cs <<<'namespace Mid; public class ShopPages : Help.Pages { }'
put L.Tests/L.Tests.csproj <<<"$(lib "" "$nunit<ProjectReference Include=\"../Lib/Lib.csproj\" /><ProjectReference Include=\"../Mid/Mid.csproj\" />")"
put L.Tests/PriceTests.cs <<<$'using NUnit.Framework;\npublic class PriceTests { [Test] public void T() => Assert.That(new Lib.Price().N, Is.EqualTo(1)); }'
put L.Tests/FinderTests.cs <<<$'using NUnit.Framework;\npublic class FinderTests { [Test] public void T() => Assert.That(new Lib.Finder().Of<FinderTests>(), Is.EqualTo(1)); }'
put L.Tests/ListTests.cs <<<$'using NUnit.Framework;\npublic class ListTests { public class BigMark { } [Test] public void T() => Assert.That(Directory.GetFiles(Environment.GetEnvironmentVariable("SCRIPTS") ?? "/"), Is.Not.Null); }'
put L.Tests/LoginTests.cs <<<$'using NUnit.Framework;\npublic class LoginTests : Mid.ShopPages { [Test] public void T() => Assert.That(Page, Is.Null); }'
put W.Tests/W.Tests.csproj <<<"$(lib "" "$nunit<FrameworkReference Include=\"Microsoft.AspNetCore.App\" /><ProjectReference Include=\"../Web/Web.csproj\" />")"
draws() { echo "using NUnit.Framework; using Microsoft.AspNetCore.Components.Web; using Microsoft.Extensions.DependencyInjection; using Microsoft.Extensions.Logging;
public class $1 { [Test] public async Task T() { var s = new ServiceCollection().AddLogging().BuildServiceProvider(); await using var r = new HtmlRenderer(s, s.GetRequiredService<ILoggerFactory>()); Assert.That(await r.Dispatcher.InvokeAsync(async () => (await r.RenderComponentAsync<Web.$2>()).ToHtmlString()), Does.Contain(\"$3\")); } }"; }
put W.Tests/CounterTests.cs <<<"$(draws CounterTests Counter 'count $1')"
put W.Tests/ShellTests.cs <<<"$(draws ShellTests Shell widget)"
put W.Tests/WordsTests.cs <<<$'using NUnit.Framework;\npublic class WordsTests { [Test] public void T() => Assert.That(new System.Resources.ResourceManager("Web.Words", typeof(Web.Mark).Assembly).GetString("Hi"), Is.EqualTo("hello")); }'
put W.Tests/PlainTests.cs <<<$'using NUnit.Framework;\npublic class PlainTests { [Test] public void T() => Assert.That(1, Is.EqualTo(1)); }'
put Old.Tests/OldSetUp.cs <<<'using NUnit.Framework; [SetUpFixture] public class OldSetUp { }'
put scripts/a.js <<<'export const a = 1'
"$bin" graph >/dev/null
git add -A
git -c user.name=a -c user.email=a@a commit -qm x
expect "all pass" "$(failed --e2e)" 0
breaks Web/Counter.razor count gone CounterTests
breaks Web/Fmt.cs '"\$"' '"E"' CounterTests
breaks Web/Words.resx hello bye WordsTests
breaks Parts/Widget.razor widget gone ShellTests
breaks L.Tests/ListTests.cs 'class BigMark' 'class BigSign' FinderTests
expect "all pass again" "$(failed --e2e)" 0
only Lib/Saver.cs Saving Storing "FinderTests ListTests"
only Old.Tests/OldSetUp.cs 'OldSetUp { }' 'OldSetUp { int a; }' ListTests
only scripts/a.js 1 2 ListTests
expect "tests of a browser" "$("$bin" list --all --e2e --json | grep -oE '"path":"[^"]*","kinds":\["e2e"\]' | cut -d'"' -f4)" L.Tests/LoginTests.cs
}

# What says the name of a type and does not use it, and what uses one without its name.
names() {
new names
put .gitignore <<<$'bin/\nobj/\n'
put Lib/Lib.csproj <<<"$(lib "" '<PackageReference Include="Microsoft.Extensions.DependencyInjection" Version="10.0.0" />')"
put Lib/Order.cs <<<'namespace Lib; public class Order { public int N => 1; }'
put Lib/Routes.cs <<<'namespace Lib; public static class Routes { public static class Order { public const string Page = "/order"; } }'
put Lib/IStore.cs <<<'namespace Lib; public interface IStore { int Get(); }'
put Lib/DiskStore.cs <<<'namespace Lib; public class DiskStore : IStore { public int Get() => 7; }'
put Lib/Shop.cs <<<'namespace Lib; public class Shop(IStore s) { public int Two() => s.Get() * 2; }'
put Lib/Setup.cs <<<$'using Microsoft.Extensions.DependencyInjection;\nnamespace Lib; public static class Setup { public static IServiceCollection AddShop(this IServiceCollection s) => s.AddSingleton<IStore, DiskStore>().AddTransient<Shop>(); }'
put Lib/App.cs <<<'namespace Lib; public class App { public int N; }'
put Lib/Apps.cs <<<'namespace Lib; public static class Apps { public static void Start(this App a) => a.N = 1; }'
put Lib/Config.cs <<<'namespace Lib; public static class Config { public static int Size; public static void Start(int n) => Size = n; }'
put Lib/Maker.cs <<<'namespace Lib; public class Maker { public static T Make<T>() => Activator.CreateInstance<T>(); }'
put Lib/Finder.cs <<<'namespace Lib; public class Finder { public static object Get(string s) => Activator.CreateInstance(Type.GetType(s)!)!; }'
put Lib/Stop.cs <<<'namespace Lib; public class Stop : Exception { public Stop() : base("database is down") { } }'
put Lib/ITask.cs <<<'namespace Lib; public interface ITask { int Go(); }'
put Lib/MailTask.cs <<<'namespace Lib; public class MailTask : ITask { public int Go() => 5; }'
put Lib/Runner.cs <<<'namespace Lib; public class Runner { public static int All() => typeof(Runner).Assembly.GetTypes().Where(t => t.IsClass && typeof(ITask).IsAssignableFrom(t)).Sum(t => ((ITask)Activator.CreateInstance(t)!).Go()); }'
put db/1.sql <<<'create table orders (n int);'
put A.Tests/A.Tests.csproj <<<"$(lib "" "$nunit<ProjectReference Include=\"../Lib/Lib.csproj\" />")"
put B.Tests/B.Tests.csproj <<<"$(lib "" "$nunit<Compile Include=\"../A.Tests/Helper.cs\" />")"
put C.Tests/C.Tests.csproj <<<"$(lib "" "$nunit")"
put A.Tests/Helper.cs <<<'public static class Helper { public static int One => 1; }'
nut() { echo "using NUnit.Framework; $2public class $1 { [Test] public void T() { $3 } }"; }
put A.Tests/OwnTests.cs <<<"$(nut OwnTests "" 'Assert.That(Helper.One, Is.EqualTo(1));')"
put B.Tests/TakenTests.cs <<<"$(nut TakenTests "" 'Assert.That(Helper.One, Is.EqualTo(1));')"
put C.Tests/ElseTests.cs <<<"$(nut ElseTests "public class Helper { } " 'Assert.That(new Helper(), Is.Not.Null);')"
put A.Tests/OrderTests.cs <<<"$(nut OrderTests "using Lib; " 'Assert.That(new Order().N, Is.EqualTo(1));')"
put A.Tests/RouteTests.cs <<<"$(nut RouteTests "using Lib; " 'Assert.That(Routes.Order.Page, Is.EqualTo("/order"));')"
put A.Tests/FakeTests.cs <<<"$(nut FakeTests "class Fake : Lib.IStore { public int Get() => 2; } " 'Assert.That(new Lib.Shop(new Fake()).Two(), Is.EqualTo(4));')"
put A.Tests/RealTests.cs <<<"$(nut RealTests "using Lib; using Microsoft.Extensions.DependencyInjection; " 'Assert.That(new ServiceCollection().AddShop().BuildServiceProvider().GetRequiredService<Shop>().Two(), Is.EqualTo(14));')"
put A.Tests/AppTests.cs <<<"$(nut AppTests "using Lib; " 'var a = new App(); a.Start(); Assert.That(a.N, Is.EqualTo(1));')"
put A.Tests/ConfigTests.cs <<<"$(nut ConfigTests "using Lib; " 'Config.Start(2); Assert.That(Config.Size, Is.EqualTo(2));')"
put A.Tests/MakerTests.cs <<<"$(nut MakerTests "" 'Assert.That(Lib.Maker.Make<Random>(), Is.Not.Null);')"
put A.Tests/FinderTests.cs <<<"$(nut FinderTests "" 'Assert.That(((dynamic)Lib.Finder.Get("Lib.Or" + "der, Lib")).N, Is.EqualTo(1));')"
put A.Tests/StopTests.cs <<<"$(nut StopTests "" 'Assert.That(new Lib.Stop().Message, Does.Contain("down"));')"
put A.Tests/RunnerTests.cs <<<"$(nut RunnerTests "" 'Assert.That(Lib.Runner.All(), Is.EqualTo(5));')"
put A.Tests/OuterTests.cs <<<$'using NUnit.Framework;\npublic class OuterTests { public class Shared { protected virtual int N => 3; [Test] public void S() => Assert.That(N, Is.EqualTo(3)); } public class Inner { [Test] public void T() => Assert.That(3, Is.EqualTo(3)); } }'
put A.Tests/HeirTests.cs <<<'public class HeirTests : OuterTests.Shared { }'
put bloodtest.rules <<<'finds Lib/Runner.cs -> Lib/*Task.cs'
"$bin" graph >/dev/null
git add -A
git -c user.name=a -c user.email=a@a commit -qm x
expect "all pass" "$(failed)" 0
expect "each file of tests ran" "$("$bin" run --all 2>&1 | grep -c 'ran no test' || true)" 0
breaks A.Tests/Helper.cs '=> 1' '=> 2' "OwnTests TakenTests"
breaks Lib/DiskStore.cs 7 8 RealTests
breaks Lib/Routes.cs '\/order' '\/orders' RouteTests
breaks Lib/Apps.cs '= 1' '= 3' AppTests
breaks Lib/Order.cs '=> 1' '=> 2' "OrderTests FinderTests"
breaks Lib/MailTask.cs 5 6 RunnerTests
breaks A.Tests/OuterTests.cs 'N => 3' 'N => 4' "OuterTests HeirTests"
breaks A.Tests/OuterTests.cs 'That(3' 'That(4' OuterTests
expect "all pass again" "$(failed)" 0
# Other changes than those above: what has passed with a change is not run for it again.
only A.Tests/Helper.cs '=> 1' '=> 11' "FinderTests OwnTests TakenTests"
only Lib/DiskStore.cs 7 9 "FinderTests RealTests"
only Lib/Routes.cs '\/order' '\/other' "FinderTests RouteTests"
only Lib/Apps.cs '= 1' '= 4' "AppTests FinderTests"
only Lib/Order.cs '=> 1' '=> 3' "FinderTests OrderTests RouteTests"
only db/1.sql 'n int' 'n bigint' ""
}

# Side by side, each in a folder of its own, and one after the other said.
all=(shop host pages names)
if [ $# -gt 1 ]; then all=("${@:2}"); fi
pids=()
for s in "${all[@]}"; do
    ("$s"; [ $fails = 0 ]) >"$work/$s.said" 2>&1 &
    pids+=($!)
done
bad=0
for i in "${!all[@]}"; do
    wait "${pids[$i]}" || bad=1
    echo "== ${all[$i]}"
    cat "$work/${all[$i]}.said"
done
[ $bad = 0 ] && echo "all as expected"
