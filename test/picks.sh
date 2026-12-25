#!/usr/bin/env bash
# Which single browser tests a change reaches: Vue behind Vite's proxy, ASP.NET, and Playwright in Chrome.
# Every file of the back end is broken once, all browser tests are run, and each that fails must have
# been picked. Needs Chrome, and the network for npm.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
bin=${BLOODTEST:-$here/build/bloodtest}
dir=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$dir"' EXIT
wrong=0
expect() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "WRONG $1: expected '$2', got '$3'"; wrong=1; fi; }
put() { mkdir -p "$(dirname "$1")"; cat > "$1"; }
affected() { "$bin" list "$@" | sed -nE 's|^  web/e2e/([a-z]+).spec.ts  \(.*|\1|p' | tr '\n' ' ' | sed 's/ $//'; }
unset CI
mkdir "$dir/app" && cd "$dir/app"
git init -q -b main .
printf 'node_modules/\nbin/\nobj/\ndist/\n' > .gitignore
put api/Api.csproj <<< '<Project Sdk="Microsoft.NET.Sdk.Web"><PropertyGroup><TargetFramework>net10.0</TargetFramework><ImplicitUsings>enable</ImplicitUsings><Nullable>enable</Nullable></PropertyGroup></Project>'
put api/Program.cs << 'END'
using Api;
var b = WebApplication.CreateBuilder(args);
b.Services.AddControllers();
b.Services.AddApi();
b.Services.AddHostedService<Clock>();
var app = b.Build();
app.UseMiddleware<Stamp>();
app.MapControllers();
app.MapTags();
app.MapGet("/health", () => "ok");
app.Run();
END
put api/Setup.cs << 'END'
namespace Api;
public static class Setup
{
    public static void AddApi(this IServiceCollection s)
    {
        s.AddSingleton<Store>();
        s.AddScoped<ITodoService, TodoService>();
        s.AddScoped<ITodoRepository, TodoRepository>();
        s.AddScoped<IUserRepository, UserRepository>();
        s.AddScoped<ISender, Sender>();
        s.AddScoped<IHandler<GetUser, string>, GetUserHandler>();
        s.AddScoped<ITagList, TagList>();
    }
}
END
put api/Store.cs <<< $'namespace Api;\npublic class Store { public string Suffix() => "!"; }'
put api/Clock.cs <<< $'namespace Api;\npublic class Clock : BackgroundService { public static string Tick = ""; protected override Task ExecuteAsync(CancellationToken t) { Tick = "tick"; return Task.CompletedTask; } }'
put api/Stamp.cs <<< $'namespace Api;\npublic class Stamp(RequestDelegate next) { public Task Invoke(HttpContext c) { c.Response.Headers["x-stamp"] = StampText.Text(); return next(c); } }'
put api/StampText.cs <<< $'namespace Api;\npublic static class StampText { public static string Text() => Clock.Tick; }'
put api/TodosController.cs <<< $'using Microsoft.AspNetCore.Mvc;\nnamespace Api;\n[ApiController, Route("[controller]")]\npublic class TodosController(ITodoService s) : ControllerBase { [HttpGet] public string[] Get() => s.All(); [HttpGet("{id:int}")] public string One(int id) => s.All()[id]; }'
put api/TodoService.cs <<< $'namespace Api;\npublic interface ITodoService { string[] All(); }\npublic class TodoService(ITodoRepository r) : ITodoService { public string[] All() => r.All().Select(x => x + "").ToArray(); }'
put api/TodoRepository.cs <<< $'namespace Api;\npublic interface ITodoRepository { string[] All(); }\npublic class TodoRepository(Store s) : ITodoRepository { public string[] All() => ["milk" + s.Suffix()]; }'
put api/UsersController.cs <<< $'using Microsoft.AspNetCore.Mvc;\nnamespace Api;\n[ApiController, Route("users")]\npublic class UsersController(ISender s) : ControllerBase { [HttpGet("{id}")] public Task<string> One(int id) => s.Send(new GetUser(id)); }'
put api/Sender.cs <<< $'namespace Api;\npublic interface IAsk<T>;\npublic interface IHandler<Q, T> { Task<T> Handle(Q q); }\npublic interface ISender { Task<T> Send<T>(IAsk<T> q); }\npublic class Sender(IServiceProvider p) : ISender { public Task<T> Send<T>(IAsk<T> q) => ((dynamic)p.GetRequiredService(typeof(IHandler<,>).MakeGenericType(q.GetType(), typeof(T)))).Handle((dynamic)q); }'
put api/GetUser.cs <<< $'namespace Api;\npublic record GetUser(int Id) : IAsk<string>;'
put api/GetUserHandler.cs <<< $'namespace Api;\npublic class GetUserHandler(IUserRepository r) : IHandler<GetUser, string> { public Task<string> Handle(GetUser q) => Task.FromResult(r.Name(q.Id)); }'
put api/UserRepository.cs <<< $'namespace Api;\npublic interface IUserRepository { string Name(int id); }\npublic class UserRepository : IUserRepository { public string Name(int id) => "ann"; }'
put api/TagEndpoints.cs <<< $'namespace Api;\npublic static class TagEndpoints { public static void MapTags(this IEndpointRouteBuilder r) { var g = r.MapGroup("/tags"); g.MapGet("/", (ITagList t) => t.All()); } }'
put api/TagList.cs <<< $'namespace Api;\npublic interface ITagList { string[] All(); }\npublic class TagList(Store s) : ITagList { public string[] All() => ["red" + s.Suffix()]; }'
put web/package.json <<< '{"name":"web","private":true,"type":"module","scripts":{"dev":"vite --port 5291 --strictPort","api":"dotnet run --project ../api --no-launch-profile --urls http://127.0.0.1:5290"},"dependencies":{"vue":"^3"},"devDependencies":{"@playwright/test":"^1.50.0","vite":"^6","@vitejs/plugin-vue":"^5"}}'
put web/vite.config.ts <<< $'import vue from "@vitejs/plugin-vue"\nexport default { plugins: [vue()], server: { host: "127.0.0.1", proxy: { "/api": { target: "http://127.0.0.1:5290", rewrite: (p: string) => p.replace("/api", "") } } } }'
put web/index.html <<< '<div id="app"></div><script type="module" src="/src/main.ts"></script>'
put web/src/main.ts <<< $'import { createApp } from "vue"\nimport App from "./App.vue"\ncreateApp(App).mount("#app")'
put web/src/App.vue <<< $'<script setup lang="ts">\nimport { ref } from "vue"\nimport { load } from "./api"\nconst what = location.hash.slice(1)\nconst text = ref("")\nif (what) load(what).then(t => text.value = t)\n</script>\n<template><h1>shop</h1><p>{{ text }}</p></template>'
put web/src/api.ts <<< $'export const load = async (what: string) => { const r = await fetch("/api/" + what); return (await r.text()) + (r.headers.get("x-stamp") ?? "") }'
put web/playwright.config.ts <<< $'import { defineConfig } from "@playwright/test"\nexport default defineConfig({ testDir: "./e2e", use: { baseURL: "http://127.0.0.1:5291", channel: "chrome" }, webServer: [{ command: "npm run api", url: "http://127.0.0.1:5290/health", timeout: 180000 }, { command: "npm run dev", url: "http://127.0.0.1:5291/", timeout: 60000 }] })'
spec() { put "web/e2e/$1.spec.ts" <<< $'import { test, expect } from "@playwright/test"\n'"test('$1', async ({ $2 }) => { $3 })"; }
spec todos page 'await page.goto("/#todos"); await expect(page.locator("p")).toHaveText("[\"milk!\"]tick")'
spec todo page 'await page.goto("/#todos/0"); await expect(page.locator("p")).toHaveText("milk!tick")'
spec user page 'await page.goto("/#users/7"); await expect(page.locator("p")).toHaveText("anntick")'
spec tags page 'await page.goto("/#tags"); await expect(page.locator("p")).toHaveText("[\"red!\"]tick")'
spec title page 'await page.goto("/"); await expect(page.locator("h1")).toHaveText("shop")'
spec direct request 'const r = await request.get("http://127.0.0.1:5290/tags"); expect(await r.json()).toEqual(["red!"])'
(cd web && PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1 npm install --silent --no-audit --no-fund)

"$bin" --e2e --pick > "$dir/out" 2>&1 || cat "$dir/out"
expect "all pass, and are written down" "6 passed, 0 failed, 0 unchanged" "$(tail -1 "$dir/out")"
expect "what a test asked for is shown" "1" "$("$bin" graph web/e2e/user.spec.ts | grep -c 'asks fetch GET /api/users/0' || true)"

# One after the other: a change that breaks the file's part, and what must be picked for it.
broken=0 missed=0 picks=0
check() { # file, from, to, what is picked
    cp "$1" "$dir/was"
    FROM=$2 TO=$3 perl -0pi -e 's/\Q$ENV{FROM}\E/$ENV{TO}/ or die "nothing to break"' "$1"
    local picked failed f; picked=$(affected --e2e --pick)
    expect "$1" "$4" "$picked"
    (cd web && PLAYWRIGHT_JSON_OUTPUT_NAME="$dir/r.json" npx playwright test --reporter=json > /dev/null 2>&1) || true
    failed=$(node -e 'const r = JSON.parse(require("fs").readFileSync(process.argv[1])); console.log(r.errors.length ? "todos todo user tags title direct" : r.suites.filter(s => s.specs.some(x => !x.ok)).map(s => s.file.split(".")[0]).join(" "))' "$dir/r.json")
    [ -n "$failed" ] || { echo "WRONG $1: the change broke nothing"; wrong=1; }
    for f in $failed; do broken=$((broken + 1)); case " $picked " in *" $f "*) ;; *) echo "MISSED $f, broken by $1"; missed=$((missed + 1)); wrong=1 ;; esac; done
    picks=$((picks + $(wc -w <<< "$picked")))
    cp "$dir/was" "$1"
}
all="direct tags title todo todos user"
check api/TodosController.cs 's.All();' '[];' "todo todos"
check api/TodoService.cs '+ ""' '+ "?"' "todo todos"
check api/TodoRepository.cs milk bread "todo todos"
check api/UsersController.cs 's.Send(new GetUser(id))' 'Task.FromResult("" + id)' "user"
check api/GetUserHandler.cs 'r.Name(q.Id)' '"bob"' "user"
check api/UserRepository.cs ann eve "user"
check api/Sender.cs '.Handle((dynamic)q)' '.Handle(null)' "user"
check api/TagEndpoints.cs 't.All()' 'new string[0]' "$all"  # it is called when the program starts
check api/TagList.cs red blue "direct tags"
check api/Store.cs '"!"' '"?"' "direct tags todo todos"
check api/StampText.cs Clock.Tick '"x"' "$all"
check api/Stamp.cs 'StampText.Text()' '"y"' "$all"
check api/Clock.cs '"tick"' '"tock"' "$all"
check api/Setup.cs 's.AddScoped<ITagList, TagList>();' '' "$all"
check api/Program.cs 'app.MapTags();' '' "$all"
check api/UserRepository.cs 'class UserRepository :' 'class UserRepository(ITimer t) :' "$all"
check web/src/api.ts '"/api/"' '"/ap/"' "$all"
check web/e2e/todos.spec.ts 'milk' 'bread' "todos"
echo "$broken failures, $missed missed; $picks of 108 picked"
[ $wrong = 0 ] && echo "all as expected"
exit $wrong
