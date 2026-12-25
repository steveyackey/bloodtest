#!/usr/bin/env bash
# A Vue front end with automatic imports and an ASP.NET back end in one repository, with their
# real tools. Takes the network for npm and NuGet.
#
#     nix develop -c test/vue_dotnet.sh [path of bloodtest]
set -euo pipefail

bin=$(realpath "${1:-build/bloodtest}")
work=$(mktemp -d)
work=$(cd "$work" && pwd -P)
trap 'rm -rf "$work" "$work.log"' EXIT
cd "$work"
git init -q -b main .
put() { mkdir -p "$(dirname "$1")"; cat >"$1"; }

put .gitignore <<<$'node_modules/\nbin/\nobj/\n*.generated.d.ts'
put web/package.json <<<'{"name":"web","type":"module","dependencies":{"vue":"^3"},"devDependencies":{"vitest":"^3","vite":"^6","@vitejs/plugin-vue":"^5","@vue/test-utils":"^2","happy-dom":"^20","unplugin-vue-components":"^28","unplugin-auto-import":"^19"}}'
put web/vite.config.ts <<'END'
import vue from '@vitejs/plugin-vue'
import Components from 'unplugin-vue-components/vite'
import AutoImport from 'unplugin-auto-import/vite'
export default {
  plugins: [vue(), Components({ dts: 'c.generated.d.ts' }), AutoImport({ imports: ['vue'], dirs: ['src/composables'], dts: 'a.generated.d.ts' })],
  resolve: { alias: { '@': new URL('./src', import.meta.url).pathname } },
  test: { environment: 'happy-dom' },
}
END
put web/src/main.css <<<'body { margin: 0 }'
put web/src/composables/useCart.ts <<<$'export function useCart() {\n  const n = ref(2)\n  return { n }\n}'
put web/src/composables/useUser.ts <<<$'export function useUser() {\n  return "ann"\n}'
put web/src/components/MyButton.vue <<<'<template><button>buy</button></template>'
put web/src/components/UserCard.vue <<<$'<script setup>\nconst user = useUser()\n</script>\n<template><p>{{ user }}</p></template>'
put web/src/views/Cart.vue <<<$'<script setup>\nconst { n } = useCart()\n</script>\n<template><div>{{ n }} <my-button /></div></template>'
put web/src/views/Cart.test.ts <<<$'import { mount } from "@vue/test-utils"\nimport { expect, test } from "vitest"\nimport Cart from "@/views/Cart.vue"\ntest("cart", () => expect(mount(Cart).text()).toBe("2 buy"))'
put web/src/components/UserCard.test.ts <<<$'import { mount } from "@vue/test-utils"\nimport { expect, test } from "vitest"\nimport UserCard from "./UserCard.vue"\ntest("user", () => expect(mount(UserCard).text()).toBe("ann"))'

put api/Api/Api.csproj <<<'<Project Sdk="Microsoft.NET.Sdk.Web"><PropertyGroup><TargetFramework>net10.0</TargetFramework><ImplicitUsings>enable</ImplicitUsings></PropertyGroup></Project>'
put api/Api/appsettings.json <<<'{ "Shop": "one" }'
put api/Api/Program.cs <<'END'
using Api;
var builder = WebApplication.CreateBuilder(args);
builder.Services.AddShop();
var app = builder.Build();
app.MapGet("/price", (IPrices p) => p.Of("tea"));
app.Run();
public partial class Program { }
END
put api/Api/Setup.cs <<<$'namespace Api;\npublic static class Setup { public static void AddShop(this IServiceCollection s) => s.AddSingleton<IPrices, Prices>(); }'
put api/Api/IPrices.cs <<<$'namespace Api;\npublic interface IPrices { int Of(string what); }'
put api/Api/Prices.cs <<<$'namespace Api;\npublic class Prices : IPrices { public int Of(string what) => 3; }'
put api/Api/Tax.cs <<<$'namespace Api;\npublic static class Tax { public static int On(int n) => n / 5; }'
put api/Api.Tests/Api.Tests.csproj <<<'<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net10.0</TargetFramework><ImplicitUsings>enable</ImplicitUsings></PropertyGroup><ItemGroup><PackageReference Include="Microsoft.NET.Test.Sdk" Version="17.11.1" /><PackageReference Include="Microsoft.AspNetCore.Mvc.Testing" Version="10.0.0" /><PackageReference Include="xunit" Version="2.9.2" /><PackageReference Include="xunit.runner.visualstudio" Version="2.8.2" /><ProjectReference Include="../Api/Api.csproj" /></ItemGroup></Project>'
put api/Api.Tests/PriceApiTests.cs <<<$'using Microsoft.AspNetCore.Mvc.Testing;\nusing Xunit;\npublic class PriceApiTests(WebApplicationFactory<Program> app) : IClassFixture<WebApplicationFactory<Program>>\n{\n    [Fact] public async Task Tea() => Assert.Equal("3", await app.CreateClient().GetStringAsync("/price"));\n}'
put api/Api.Tests/TaxTests.cs <<<$'using Api;\nusing Xunit;\npublic class TaxTests { [Fact] public void Fifth() => Assert.Equal(2, Tax.On(10)); }'

(cd web && npm install --silent --no-audit --no-fund)

fails=0
would() { "$bin" list | sed -n 's/^  \([^ ]*\)  (.*/\1/p' | sort | tr '\n' ' ' | sed 's/ $//'; }
expect() {
    local got; got=$(would)
    if [ "$got" = "$2" ]; then echo "ok    $1"; else echo "WRONG $1"; echo "  want: $2"; echo "  got:  $got"; fails=$((fails + 1)); fi
}
passes() {
    if "$bin" >"$work.log" 2>&1; then echo "ok    $1"; else echo "WRONG $1"; cat "$work.log"; fails=$((fails + 1)); fi
}
cart=web/src/views/Cart.test.ts user=web/src/components/UserCard.test.ts
price=api/Api.Tests/PriceApiTests.cs tax=api/Api.Tests/TaxTests.cs

passes "both sides pass"
expect "nothing to do then" ""

sed -i.bak 's/>buy</>take</' web/src/components/MyButton.vue && rm web/src/components/MyButton.vue.bak
expect "a component that no import names" "$cart"
if "$bin" >"$work.log" 2>&1; then echo "WRONG the test of it fails"; fails=$((fails + 1)); else echo "ok    the test of it fails"; fi
sed -i.bak 's/>take</>buy</' web/src/components/MyButton.vue && rm web/src/components/MyButton.vue.bak
expect "what failed runs again, though all is as before" "$cart"
passes "and passes"

echo 'export const none = 0' >>web/src/composables/useUser.ts
expect "a composable that no import names" "$user"
passes "it passes"
echo 'p { margin: 0 }' >>web/src/main.css
expect "a style that no tested code uses" ""

sed -i.bak 's/=> 3/=> 4/' api/Api/Prices.cs && rm api/Api/Prices.cs.bak
expect "a service behind an endpoint" "$price"
if "$bin" >"$work.log" 2>&1; then echo "WRONG the endpoint's test fails"; fails=$((fails + 1)); else echo "ok    the endpoint's test fails"; fi
sed -i.bak 's/=> 4/=> 3/' api/Api/Prices.cs && rm api/Api/Prices.cs.bak
passes "and passes"
echo 'public class More { }' >>api/Api/Tax.cs
expect "a class that the app does not use" "$tax"
passes "it passes"
echo '{ "Shop": "two" }' >api/Api/appsettings.json
expect "settings are the back end's" "$price $tax"
passes "the back end passes"

[ $fails = 0 ] && echo "all as expected" || { echo "$fails wrong"; exit 1; }
