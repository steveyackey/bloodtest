#!/usr/bin/env bash
# EF Core, MediatR and Microsoft.Testing.Platform (xunit v3, MSTest and NUnit), and NUnit the
# older way too, with their real tools.
# None of the classes that matter here is named by the code that uses it. Takes the network for
# NuGet.
#
#     nix develop -c test/dotnet.sh [path of bloodtest]
set -euo pipefail

bin=$(realpath "${1:-build/bloodtest}")
work=$(mktemp -d)
work=$(cd "$work" && pwd -P)
trap 'rm -rf "$work" "$work.log"' EXIT
cd "$work"
git init -q -b main .
put() { mkdir -p "$(dirname "$1")"; cat >"$1"; }

put .gitignore <<<$'bin/\nobj/\nTestResults/'
put global.json <<<'{ "test": { "runner": "Microsoft.Testing.Platform" } }'
put Directory.Build.props <<<'<Project><PropertyGroup><TargetFramework>net10.0</TargetFramework><ImplicitUsings>enable</ImplicitUsings></PropertyGroup></Project>'
put Shop/Shop.csproj <<<'<Project Sdk="Microsoft.NET.Sdk"><ItemGroup><PackageReference Include="Microsoft.EntityFrameworkCore.Sqlite" Version="10.0.0" /><PackageReference Include="MediatR" Version="12.4.1" /></ItemGroup></Project>'
put Shop/Tea.cs <<<$'namespace Shop;\npublic class Tea { public int Id { get; set; } public string Name { get; set; } = ""; }'
put Shop/ShopDb.cs <<'END'
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Diagnostics;
namespace Shop;
public class ShopDb(DbContextOptions<ShopDb> o) : DbContext(o)
{
    public DbSet<Tea> Teas => Set<Tea>();
    protected override void OnConfiguring(DbContextOptionsBuilder b) => b.ConfigureWarnings(w => w.Ignore(RelationalEventId.PendingModelChangesWarning));
    protected override void OnModelCreating(ModelBuilder b) => b.ApplyConfigurationsFromAssembly(typeof(ShopDb).Assembly);
}
END
put Shop/TeaMap.cs <<'END'
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Metadata.Builders;
namespace Shop;
public class TeaMap : IEntityTypeConfiguration<Tea>
{
    public void Configure(EntityTypeBuilder<Tea> b) => b.ToTable("tea");
}
END
put Shop/Migrations/1_Init.cs <<'END'
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;
namespace Shop.Migrations;
[DbContext(typeof(ShopDb))]
[Migration("1_Init")]
public class Init : Migration
{
    protected override void Up(MigrationBuilder b)
    {
        b.Sql("create table tea (Id integer primary key, Name text not null)");
        b.Sql("insert into tea values (1, 'green')");
    }
}
END
put Shop/Ask.cs <<<$'using MediatR;\nnamespace Shop;\npublic record Ask(int N) : IRequest<int>;'
put Shop/Twice.cs <<<$'using MediatR;\nnamespace Shop;\npublic class Twice : IRequestHandler<Ask, int> { public Task<int> Handle(Ask a, CancellationToken c) => Task.FromResult(a.N * 2); }'
put Shop/Tax.cs <<<$'namespace Shop;\npublic static class Tax { public static int On(int n) => n / 5; }'
put Shop/Round.cs <<<$'namespace Shop;\npublic static class Round { public static int Up(int n) => n + 1; }'
put Shop/Trim.cs <<<$'namespace Shop;\npublic static class Trim { public static int Off(int n) => n - 1; }'

put XTests/XTests.csproj <<<'<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><OutputType>Exe</OutputType></PropertyGroup><ItemGroup><PackageReference Include="xunit.v3" Version="3.2.0" /><PackageReference Include="Microsoft.Extensions.DependencyInjection" Version="10.0.0" /><PackageReference Include="Microsoft.Extensions.Logging" Version="10.0.0" /><ProjectReference Include="../Shop/Shop.csproj" /></ItemGroup></Project>'
put XTests/DbTests.cs <<'END'
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;
using Shop;
using Xunit;
namespace XTests;
public class DbTests
{
    [Fact] public void Seeded()
    {
        using var c = new SqliteConnection("Data Source=:memory:");
        c.Open();
        using var db = new ShopDb(new DbContextOptionsBuilder<ShopDb>().UseSqlite(c).Options);
        db.Database.Migrate();
        Assert.Equal("green", db.Teas.Single().Name);
    }
}
END
put XTests/AskTests.cs <<'END'
using MediatR;
using Microsoft.Extensions.DependencyInjection;
using Shop;
using Xunit;
namespace XTests;
public class AskTests
{
    [Fact] public async Task Doubles()
    {
        var s = new ServiceCollection();
        s.AddLogging();
        s.AddMediatR(c => c.RegisterServicesFromAssembly(typeof(Ask).Assembly));
        Assert.Equal(4, await s.BuildServiceProvider().GetRequiredService<IMediator>().Send(new Ask(2)));
    }
}
END
put XTests/TaxTests.cs <<<$'using Shop;\nusing Xunit;\nnamespace XTests;\npublic class TaxTests { [Fact] public void Fifth() => Assert.Equal(2, Tax.On(10)); }'
put MTests/MTests.csproj <<<'<Project Sdk="MSTest.Sdk/4.0.1"><ItemGroup><ProjectReference Include="../Shop/Shop.csproj" /></ItemGroup></Project>'
put MTests/RoundTests.cs <<<$'using Shop;\nnamespace MTests;\n[TestClass] public class RoundTests { [TestMethod] public void Up() => Assert.AreEqual(3, Round.Up(2)); }'
put MTests/TrimTests.cs <<<$'using Shop;\nnamespace MTests;\n[TestClass] public class TrimTests { [TestMethod] public void Off() => Assert.AreEqual(1, Trim.Off(2)); }'

# NUnit on the new platform, and with the adapter for the old one.
put NNew/NNew.csproj <<<'<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><OutputType>Exe</OutputType><EnableNUnitRunner>true</EnableNUnitRunner></PropertyGroup><ItemGroup><PackageReference Include="NUnit" Version="4.4.0" /><PackageReference Include="NUnit3TestAdapter" Version="6.0.0" /><PackageReference Include="Microsoft.Testing.Extensions.TrxReport" Version="2.0.2" /></ItemGroup></Project>'
put NNew/Calc.cs <<<$'namespace NNew;\npublic static class Calc { public static int Add(int a, int b) => a + b; }'
put NNew/Start.cs <<<$'namespace NNew;\npublic static class Start { public static int At; }'
put NNew/Text.cs <<<$'namespace NNew;\npublic static class Text { public static string Loud(string s) => s.ToUpper(); }'
put NNew/Setup.cs <<<$'using NUnit.Framework;\nnamespace NNew;\n[SetUpFixture] public class Setup { [OneTimeSetUp] public void Go() => Start.At = 7; }'
put NNew/CalcTests.cs <<<$'using NUnit.Framework;\nnamespace NNew;\n[TestFixture(1)] [TestFixture(2)] public class CalcTests(int d) { [TestCase(1, 2, 3)] [TestCase(2, 2, 4)] public void Add(int a, int b, int c) => Assert.That(Calc.Add(a, b), Is.EqualTo(c)); [Test] public void Begun() => Assert.That(Start.At, Is.EqualTo(7)); }'
put NNew/TextTests.cs <<<$'using NUnit.Framework;\nnamespace NNew;\npublic class TextTests { [Test] public void Loud() => Assert.That(Text.Loud("a"), Is.EqualTo("A")); }'
put old/global.json <<<'{ }'
put old/NOld/NOld.csproj <<<'<Project Sdk="Microsoft.NET.Sdk"><ItemGroup><PackageReference Include="Microsoft.NET.Test.Sdk" Version="18.0.1" /><PackageReference Include="NUnit" Version="4.4.0" /><PackageReference Include="NUnit3TestAdapter" Version="6.0.0" /></ItemGroup></Project>'
put old/NOld/Calc.cs <<<$'namespace NOld;\npublic static class Calc { public static int Add(int a, int b) => a + b; }'
put old/NOld/Start.cs <<<$'namespace NOld;\npublic static class Start { public static int At; }'
put old/NOld/Text.cs <<<$'namespace NOld;\npublic static class Text { public static string Loud(string s) => s.ToUpper(); }'
put old/NOld/Setup.cs <<<$'using NUnit.Framework;\nnamespace NOld;\n[SetUpFixture] public class Setup { [OneTimeSetUp] public void Go() => Start.At = 7; }'
put old/NOld/CalcTests.cs <<<$'using NUnit.Framework;\nnamespace NOld;\n[TestFixture(1)] [TestFixture(2)] public class CalcTests(int d) { [TestCase(1, 2, 3)] [TestCase(2, 2, 4)] public void Add(int a, int b, int c) => Assert.That(Calc.Add(a, b), Is.EqualTo(c)); [Test] public void Begun() => Assert.That(Start.At, Is.EqualTo(7)); }'
put old/NOld/TextTests.cs <<<$'using NUnit.Framework;\nnamespace NOld;\npublic class TextTests { [Test] public void Loud() => Assert.That(Text.Loud("a"), Is.EqualTo("A")); }'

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
    if "$bin" >"$work.log" 2>&1; then echo "WRONG $1"; fails=$((fails + 1)); else echo "ok    $1"; fi
}
swap() { sed -i.bak "s/$2/$3/" "$1" && rm "$1.bak"; }
db=XTests/DbTests.cs ask=XTests/AskTests.cs tax=XTests/TaxTests.cs round=MTests/RoundTests.cs trim=MTests/TrimTests.cs

passes "all frameworks pass"
expect "nothing to do then" ""

swap Shop/TeaMap.cs '"tea"' '"coffee"'
expect "an entity configuration, found by reflection" "$db"
fails_ "the test of it fails"
swap Shop/TeaMap.cs '"coffee"' '"tea"'
passes "and passes"

swap Shop/Migrations/1_Init.cs green black
expect "a migration" "$db"
fails_ "the test of it fails"
swap Shop/Migrations/1_Init.cs black green
passes "and passes"

swap Shop/Twice.cs 'N \* 2' 'N * 3'
expect "a MediatR handler" "$ask"
swap Shop/Tax.cs 'n \/ 5' 'n \/ 5 + 0'
expect "and a class beside it" "$ask $tax"
fails_ "the handler's test fails"
expect "xunit reports which one" "$ask"
swap Shop/Twice.cs 'N \* 3' 'N * 2'
passes "and passes"

swap Shop/Round.cs 'n + 1' 'n + 2'
expect "a class that only MSTest covers" "$round"
swap Shop/Trim.cs 'n - 1' 'n - 1 + 0'
fails_ "its test fails"
expect "MSTest reports which one" "$round"
swap Shop/Round.cs 'n + 2' 'n + 1'
passes "and passes"
expect "and all is done" ""

for n in NNew old/NOld; do
    swap $n/Calc.cs 'a + b' 'a - b'
    expect "NUnit in $n: the fixture of that class" "$n/CalcTests.cs"
    swap $n/Text.cs 's.ToUpper()' 's.ToUpper().Trim()'
    fails_ "it fails"
    # On the new platform its adapter gives the namespace for the class of a fixture with arguments,
    # so which of them failed is not known.
    if [ $n = NNew ]; then expect "NUnit in $n fails as one" "$n/CalcTests.cs $n/TextTests.cs"; else expect "NUnit in $n reports which one" "$n/CalcTests.cs"; fi
    swap $n/Calc.cs 'a - b' 'a + b'
    passes "and passes"
    swap $n/Setup.cs 'At = 7' 'At = 6 + 1'
    expect "NUnit in $n: a SetUpFixture is for every test there" "$n/CalcTests.cs $n/TextTests.cs"
    passes "and they pass"
done
expect "and all is done" ""

[ $fails = 0 ] && echo "all as expected" || { echo "$fails wrong"; exit 1; }
