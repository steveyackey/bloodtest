#!/usr/bin/env bash
# Playwright's tests in front of a C# API: what affects them, and what a pass is worth. They ask the
# API directly, so no browser is needed. Needs the network once, for Playwright.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
bin=${BLOODTEST:-$here/build/bloodtest}
dir=$(cd "$(mktemp -d)" && pwd -P)
server=
trap '[ -z "$server" ] || kill "$server" 2> /dev/null || true; rm -rf "$dir"' EXIT
wrong=0
expect() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "WRONG $1: expected '$2', got '$3'"; wrong=1; fi; }
put() { mkdir -p "$(dirname "$1")"; cat > "$1"; }
affected() { "$bin" list "$@" | sed -nE 's/^  ([^ ]+)  \(.*/\1/p' | tr '\n' ' ' | sed 's/ $//'; }
unset CI
mkdir "$dir/app" && cd "$dir/app"
git init -q -b main .
printf 'node_modules/\nbin/\nobj/\n' > .gitignore
put api/Api/Api.csproj <<< '<Project Sdk="Microsoft.NET.Sdk.Web"><PropertyGroup><TargetFramework>net10.0</TargetFramework><ImplicitUsings>enable</ImplicitUsings></PropertyGroup></Project>'
put api/Api/Program.cs <<< $'using Api;\nvar b = WebApplication.CreateBuilder(args);\nb.Services.AddControllers();\nb.Services.AddScoped<ITodoService, TodoService>();\nb.Services.AddScoped<ITodoRepository, TodoRepository>();\nvar app = b.Build();\napp.MapControllers();\napp.MapGet("/health", () => "ok");\napp.Run();'
put api/Api/TodosController.cs <<< $'using Microsoft.AspNetCore.Mvc;\nnamespace Api;\n[ApiController, Route("todos")]\npublic class TodosController(ITodoService s) : ControllerBase { [HttpGet] public string[] Get() => s.All(); }'
put api/Api/TodoService.cs <<< $'namespace Api;\npublic interface ITodoService { string[] All(); }\npublic class TodoService(ITodoRepository r) : ITodoService { public string[] All() => r.All(); }'
put api/Api/TodoRepository.cs <<< $'namespace Api;\npublic interface ITodoRepository { string[] All(); }\npublic class TodoRepository : ITodoRepository { public string[] All() => ["milk"]; }'
put mail/Mail.csproj <<< '<Project Sdk="Microsoft.NET.Sdk"></Project>'
put mail/Send.cs <<< 'public class Send { }'
put web/package.json <<< '{"name":"web","private":true,"scripts":{"api":"dotnet run --project ../api/Api --no-launch-profile --urls http://127.0.0.1:5187"},"devDependencies":{"@playwright/test":"^1.50.0"}}'
put web/playwright.config.ts <<< $'import { defineConfig } from "@playwright/test"\nexport default defineConfig({ testDir: "./e2e", use: { baseURL: "http://127.0.0.1:5187" }, webServer: { command: "npm run api", url: "http://127.0.0.1:5187/health", reuseExistingServer: !process.env.CI, timeout: 180000 } })'
put web/e2e/todos.spec.ts <<< $'import { test, expect } from "@playwright/test"\ntest("list", async ({ request }) => { expect(await (await request.get("/todos")).json()).toEqual(["milk"]) })'
put web/e2e/health.spec.ts <<< $'import { test, expect } from "@playwright/test"\ntest("health", async ({ request }) => { expect((await request.get("/health")).ok()).toBe(true) })'
(cd web && PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1 npm install --silent --no-audit --no-fund)
both="web/e2e/health.spec.ts web/e2e/todos.spec.ts"

"$bin" > "$dir/out"
expect "they wait to be asked for" "0 to run, 0 unchanged" "$(tail -1 "$dir/out" | cut -d';' -f1)"
"$bin" --e2e > "$dir/out" 2>&1 || cat "$dir/out"
expect "they run and pass" "2 passed, 0 failed, 0 unchanged" "$(tail -1 "$dir/out")"
expect "nothing to do then" "" "$(affected --e2e)"
echo '// why' >> api/Api/TodoRepository.cs
expect "a comment in the repository" "" "$(affected --e2e)"
echo 'public class More { }' >> mail/Send.cs
expect "a service that it does not start" "" "$(affected --e2e)"
sed -i.bak 's/milk/bread/' api/Api/TodoRepository.cs && rm api/Api/TodoRepository.cs.bak
expect "the repository behind service and controller" "$both" "$(affected)"
"$bin" --e2e > "$dir/out" 2>&1 && expect "it fails" fails passes
expect "only the test that shows it fails" "1 passed, 1 failed, 0 unchanged" "$(tail -1 "$dir/out")"
sed -i.bak 's/bread/milk/' api/Api/TodoRepository.cs && rm api/Api/TodoRepository.cs.bak
"$bin" --e2e > "$dir/out" 2>&1 || cat "$dir/out"
expect "put right" "1 passed, 0 failed, 1 unchanged" "$(tail -1 "$dir/out")"

# Someone else's server on the same port.
echo 'public class Also { }' >> api/Api/TodoRepository.cs
node -e 'require("http").createServer((q, r) => { r.setHeader("content-type", "application/json"); r.end("[\"milk\"]") }).listen(5187, "127.0.0.1")' &
server=$!
sleep 1
"$bin" --e2e > "$dir/out" 2>&1 || cat "$dir/out"
kill "$server"; wait "$server" 2> /dev/null || true; server=
expect "a pass against another server is not kept" "$both" "$(affected)"

expect "only units" "" "$(affected --only unit)"
expect "only browser tests" "$both" "$(affected --only e2e)"
expect "one by its name" "web/e2e/health.spec.ts" "$(affected web/e2e/health.spec.ts)"
[ $wrong = 0 ] && echo "all as expected"
exit $wrong
