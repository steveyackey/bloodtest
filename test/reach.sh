#!/usr/bin/env bash
# .NET: a test class of which all reachable code is as it was when it passed does not run again. Needs
# dotnet, and the network for NuGet.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
bin=$(realpath "${1:-$here/build/bloodtest}")
dir=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$dir"' EXIT
unset CI
wrong=0
put() { mkdir -p "$(dirname "$1")"; cat > "$1"; }
# What ran leaves a file.
ran() { rm -rf "$dir/ran"; mkdir "$dir/ran"; "$bin" "$@" > "$dir/out" 2>&1 || true; ls "$dir/ran" | tr '\n' ' ' | sed 's/ $//'; }
expect() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "WRONG $1: expected '$2', got '$3'"; sed 's/^/      /' "$dir/out" | tail -25; wrong=1; fi; }
mkdir "$dir/w" && cd "$dir/w" && git init -q .
export RAN="$dir/ran"
printf 'bin/\nobj/\n' > .gitignore
net=net$(dotnet --version | cut -d. -f1).0
put lib/Lib.csproj <<< "<Project Sdk=\"Microsoft.NET.Sdk\"><PropertyGroup><TargetFramework>$net</TargetFramework></PropertyGroup></Project>"
put t/T.csproj <<< "<Project Sdk=\"Microsoft.NET.Sdk\"><PropertyGroup><TargetFramework>$net</TargetFramework><ImplicitUsings>enable</ImplicitUsings></PropertyGroup><ItemGroup><PackageReference Include=\"Microsoft.NET.Test.Sdk\" Version=\"17.14.1\" /><PackageReference Include=\"xunit\" Version=\"2.9.3\" /><PackageReference Include=\"xunit.runner.visualstudio\" Version=\"3.1.5\" /><ProjectReference Include=\"../lib/Lib.csproj\" /></ItemGroup></Project>"
# One file that all tests use, with a part for each.
put lib/All.cs << 'END'
namespace Lib;
public interface IShape { int Size(); }
public class Square : IShape { public int Size() => 4; }
public class Circle : IShape { public int Size() => 5; }
public enum Kind { Big, Small }
public class Card { public string Name => "card"; public int Hidden() => 1; }
public static class All {
    public const int Limit = 7;
    static readonly int[] table = [1, 2, 3, 4, 5, 6, 7, 8, 9];
    public static int One() => 1;
    public static int Two() => Three() + 1;
    static int Three() => 2;
    public static int Of(IShape s) => s.Size();
    public static async Task<int> Later() { await Task.Yield(); return 3; }
    public static int Fourth() => table[3];
    public static IEnumerable<string> Found() => typeof(All).Assembly.GetTypes().Select(t => t.Name);
}
END
sed -i.x '1i\
using System; using System.Linq; using System.Collections.Generic; using System.Threading.Tasks;' lib/All.cs; rm lib/All.cs.x
one() { put t/$1.cs <<< "using Lib; using Xunit; public class $1 { [Fact] public $3 Ok() { File.WriteAllText(Path.Combine(Environment.GetEnvironmentVariable(\"RAN\")!, \"$1\"), \"\"); $2 } }"; }
one AOne 'Assert.True(All.One() > 0);' void
one BTwo 'Assert.True(All.Two() > 0);' void
one CSquare 'Assert.True(All.Of(new Square()) > 0);' void
one DCircle 'Assert.True(All.Of(new Circle()) > 0);' void
one ELater 'Assert.True(await All.Later() > 0);' 'async Task'
one FLimit 'Assert.NotEqual(0, All.Limit);' void
one GFound 'Assert.NotEmpty(All.Found());' void
one HTable 'Assert.True(All.Fourth() > 0);' void
one ICard 'Assert.NotEmpty(System.Text.Json.JsonSerializer.Serialize(new Card()));' void
one JKind 'Assert.NotEmpty(Kind.Big.ToString());' void
git add -A
all='AOne BTwo CSquare DCircle ELater FLimit GFound HTable ICard JKind'
expect "all run at first" "$all" "$(ran)"
expect "then none" "" "$(ran)"
change() { sed -i.x "$2" lib/All.cs; rm lib/All.cs.x; expect "$1" "$3" "$(ran)"; }
# GFound looks through the whole assembly of the library, so it runs for any edit there.
change "a method runs who calls it" 's/One() => 1/One() => 11/' 'AOne GFound'
expect "and it says so" "1" "$(grep -c '8 can reach only' "$dir/out")"
change "also through another" 's/Three() => 2/Three() => 22/' 'BTwo GFound'
change "a class that comes in as an interface" 's/=> 5/=> 55/' 'DCircle GFound'
change "what is awaited" 's/return 3/return 33/' 'ELater GFound'
change "a constant, though the compiler copies it" 's/Limit = 7/Limit = 77/' 'AOne BTwo CSquare DCircle ELater FLimit GFound HTable'
change "a table in a static field, with all that use its class" 's/8, 9\]/8, 99]/' 'AOne BTwo CSquare DCircle ELater GFound HTable'
change "a property that only a library reads" 's/"card"/"cards"/' 'GFound ICard'
change "names of an enum" 's/Big, Small/Big, Small, Tiny/' 'GFound JKind'
change "a comment runs nothing" 's/^namespace Lib;/namespace Lib; \/\/ x/' ''
sed -i.x 's/One() => 11/One() => 1/' lib/All.cs; rm lib/All.cs.x
"$bin" > /dev/null 2>&1; sed -i.x 's/> 0/> 100/' t/BTwo.cs; rm t/BTwo.cs.x
expect "a test that changed runs, and fails" 'BTwo' "$(ran)"
expect "a failure runs again" 'BTwo' "$(ran)"
[ $wrong = 0 ] && echo "all as expected"
exit $wrong
