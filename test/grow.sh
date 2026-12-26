#!/usr/bin/env bash
# Grows an application from a handful of files, feature by feature. After each step every file
# that matters is changed once, and what would run is compared with what a person who knows the
# application says has to. The tools are stand-ins that do nothing: only the choice is looked at.
#
#     test/grow.sh [path of bloodtest]
set -euo pipefail

bin=$(realpath "${1:-${BLOODTEST:-$(dirname "$0")/../build/bloodtest}}")
work=$(mktemp -d)
work=$(cd "$work" && pwd -P)
trap 'rm -rf "$work"' EXIT
mkdir "$work/tools" "$work/app"
for t in dotnet npx node go cargo python3 blood lake lean tlc tlapm jest vitest; do printf '#!/bin/sh\nexit 0\n' >"$work/tools/$t"; chmod +x "$work/tools/$t"; done
export PATH="$work/tools:$PATH"
cd "$work/app"
git init -q -b main .
# As if the packages were installed.
mkdir node_modules
put() { mkdir -p "$(dirname "$1")"; cat >"$1"; }

wrong=0 looks=0
would() { "$bin" list | sed -n 's/^  \([^ ]*\)  (.*/\1/p' | sed -E 's/(\.test)?\.(tsx?|cs|py|cfg|lean)$//; s/.*\/([^/]*)$/\1/' | sort | tr '\n' ' ' | sed 's/ $//'; }
step() { "$bin" run >/dev/null; [ -z "$(would)" ] || { echo "WRONG $1: not all is done"; wrong=$((wrong + 1)); }; echo "$1"; }
# Changes a file in earnest, compares, and puts it back.
t() {
    local f=$1 want got
    want=$(echo "${2:-}" | tr ' ' '\n' | sort | tr '\n' ' ' | sed 's/^ *//; s/ *$//')
    cp -p "$f" "$work/keep"
    case $f in
        *.cs) echo 'public class Probe { }' >>"$f" ;;
        *.vue) echo '<template><i>probe</i></template>' >>"$f" ;;
        *.json) sed -i.bak 's/{/{ "probe": 1,/' "$f" && rm "$f.bak" ;;
        *.py) echo 'probe = 1' >>"$f" ;;
        *.go) echo 'var probe = 1' >>"$f" ;;
        *.rs) echo 'pub fn probe() {}' >>"$f" ;;
        *.sql) echo 'select 1;' >>"$f" ;;
        *.lean) echo 'def probe := 1' >>"$f" ;;
        *.tla) sed -i.bak 's/^====/Probe == 1\n====/' "$f" && rm "$f.bak" ;;
        *.cfg) echo 'INVARIANT Probe' >>"$f" ;;
        *) echo 'export const probe = 1' >>"$f" ;;
    esac
    got=$(would)
    looks=$((looks + 1))
    if [ "$got" != "$want" ]; then echo "WRONG $f"; echo "  want: $want"; echo "  got:  $got"; "$bin" list | grep '(' | sed 's/^/    /' | head -${WHY:-0}; wrong=$((wrong + 1)); fi
    cp -p "$work/keep" "$f"
}

# 1. A class with a test, a component with a test.
put api/Api/Api.csproj <<<'<Project Sdk="Microsoft.NET.Sdk.Web"><PropertyGroup><TargetFramework>net10.0</TargetFramework></PropertyGroup></Project>'
put api/Api/Todo.cs <<<$'namespace Api;\npublic record Todo(int Id, string Title);'
put api/Api/Titles.cs <<<$'namespace Api;\npublic static class Titles { public static string Tidy(string s) => s.Trim(); }'
put api/Api.Tests/Api.Tests.csproj <<<'<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net10.0</TargetFramework></PropertyGroup><ItemGroup><PackageReference Include="Microsoft.NET.Test.Sdk" Version="17.11.1" /><PackageReference Include="xunit" Version="2.9.2" /><ProjectReference Include="../Api/Api.csproj" /></ItemGroup></Project>'
put api/Api.Tests/TitlesTests.cs <<<$'using Api;\nusing Xunit;\npublic class TitlesTests { [Fact] public void Trims() => Assert.Equal("a", Titles.Tidy(" a ")); }'
put web/package.json <<<'{"name":"web","dependencies":{"vue":"3"},"devDependencies":{"vitest":"3","@vue/test-utils":"2"}}'
put web/vite.config.ts <<<$'import { fileURLToPath } from "node:url"\nexport default { resolve: { alias: { "@": fileURLToPath(new URL("./src", import.meta.url)) } } }'
put web/src/components/TodoItem.vue <<<$'<script setup lang="ts">\nimport { short } from "@/lib/text"\ndefineProps<{ title: string }>()\n</script>\n<template><li>{{ short(title) }}</li></template>'
put web/src/lib/text.ts <<<'export const short = (s: string) => s.slice(0, 9)'
put web/src/components/TodoItem.test.ts <<<$'import { mount } from "@vue/test-utils"\nimport { expect, test } from "vitest"\nimport TodoItem from "./TodoItem.vue"\ntest("item", () => expect(mount(TodoItem, { props: { title: "a" } }).text()).toBe("a"))'
step "1. a class and a component"
t api/Api/Titles.cs TitlesTests
t api/Api/Todo.cs ""
t web/src/lib/text.ts TodoItem
t web/src/components/TodoItem.vue TodoItem
t web/vite.config.ts TodoItem
t web/package.json TodoItem

# 2. An endpoint tested over HTTP, a client made from it, a list that uses the client.
put api/Api/Program.cs <<<$'using Api;\nvar builder = WebApplication.CreateBuilder(args);\nbuilder.Services.AddSingleton<ITodos, Todos>();\nvar app = builder.Build();\napp.MapTodos();\napp.Run();\npublic partial class Program { }'
put api/Api/TodoEndpoints.cs <<<$'namespace Api;\npublic static class TodoEndpoints { public static void MapTodos(this WebApplication app) => app.MapGet("/todos", (ITodos t) => t.All()); }'
put api/Api/ITodos.cs <<<$'namespace Api;\npublic interface ITodos { Todo[] All(); }'
put api/Api/Todos.cs <<<$'namespace Api;\npublic class Todos : ITodos { public Todo[] All() => [new(1, Titles.Tidy("a "))]; }'
put api/Api.Tests/TodoApiTests.cs <<<$'using Microsoft.AspNetCore.Mvc.Testing;\nusing Xunit;\npublic class TodoApiTests(WebApplicationFactory<Program> app) : IClassFixture<WebApplicationFactory<Program>> { [Fact] public async Task Lists() => Assert.Contains("a", await app.CreateClient().GetStringAsync("/todos")); }'
put web/src/api/client.ts <<<$'// Made from the API by a tool.\nexport interface Todo { id: number; title: string }\nexport const getTodos = async (): Promise<Todo[]> => (await fetch("/todos")).json()'
put web/src/composables/useTodos.ts <<<$'import { ref } from "vue"\nimport { getTodos, type Todo } from "@/api/client"\nexport function useTodos() { const todos = ref<Todo[]>([]); getTodos().then((t) => (todos.value = t)); return { todos } }'
put web/src/views/TodoList.vue <<<$'<script setup lang="ts">\nimport TodoItem from "@/components/TodoItem.vue"\nimport { useTodos } from "@/composables/useTodos"\nconst { todos } = useTodos()\n</script>\n<template><TodoItem v-for="t in todos" :key="t.id" :title="t.title" /></template>'
put web/src/views/TodoList.test.ts <<<$'import { mount } from "@vue/test-utils"\nimport { test } from "vitest"\nimport TodoList from "./TodoList.vue"\ntest("list", () => { mount(TodoList) })'
step "2. an endpoint and its client"
t api/Api/Titles.cs "TitlesTests TodoApiTests"
t api/Api/Todo.cs TodoApiTests
t api/Api/Todos.cs TodoApiTests
t api/Api/TodoEndpoints.cs TodoApiTests
t web/src/api/client.ts TodoList
t web/src/composables/useTodos.ts TodoList
t web/src/lib/text.ts "TodoItem TodoList"
t web/src/views/TodoList.vue TodoList

# 3. A database: EF Core with its settings in a class of their own, MediatR, SQL.
put api/Api/Data/AppDb.cs <<<$'using Microsoft.EntityFrameworkCore;\nnamespace Api.Data;\npublic class AppDb(DbContextOptions<AppDb> o) : DbContext(o) {\n  public DbSet<Todo> Todos => Set<Todo>();\n  protected override void OnModelCreating(ModelBuilder b) => b.ApplyConfigurationsFromAssembly(typeof(AppDb).Assembly);\n}'
put api/Api/Data/TodoMap.cs <<<$'using Microsoft.EntityFrameworkCore;\nnamespace Api.Data;\npublic class TodoMap : IEntityTypeConfiguration<Todo> { public void Configure(EntityTypeBuilder<Todo> b) => b.HasKey(t => t.Id); }'
put api/Api/Features/AddTodo.cs <<<$'using MediatR;\nnamespace Api.Features;\npublic record AddTodo(string Title) : IRequest<int>;\npublic class AddTodoHandler(Api.Data.AppDb db) : IRequestHandler<AddTodo, int> { public async Task<int> Handle(AddTodo r, CancellationToken c) { db.Add(new Todo(0, r.Title)); return await db.SaveChangesAsync(c); } }'
put api/Api/Setup.cs <<<$'using MediatR;\nnamespace Api;\npublic static class Setup { public static void AddAll(this IServiceCollection s) => s.AddMediatR(c => c.RegisterServicesFromAssembly(typeof(Setup).Assembly)); }'
put api/Api/Program.cs <<<$'using Api;\nvar builder = WebApplication.CreateBuilder(args);\nbuilder.Services.AddSingleton<ITodos, Todos>();\nbuilder.Services.AddAll();\nvar app = builder.Build();\napp.MapTodos();\napp.Run();\npublic partial class Program { }'
put api/Api.Tests/AppDbTests.cs <<<$'using Api.Data;\nusing Xunit;\npublic class AppDbTests { [Fact] public void Maps() { using var db = new AppDb(new()); Assert.NotNull(db.Model); } }'
put api/Api/Unused.cs <<<$'namespace Api;\npublic class Unused { }'
step "3. a database and a mediator"
t api/Api/Data/TodoMap.cs "AppDbTests TodoApiTests"
t api/Api/Data/AppDb.cs "AppDbTests TodoApiTests"
t api/Api/Features/AddTodo.cs TodoApiTests
t api/Api/Titles.cs "TitlesTests TodoApiTests"
t api/Api/Unused.cs ""
t web/src/lib/text.ts "TodoItem TodoList"

# 4. A package shared by the web and a phone app, and a page that is loaded late.
put packages/kit/package.json <<<'{"name":"@app/kit","main":"src/index.ts"}'
put packages/kit/src/index.ts <<<$'export * from "./dates"\nexport * from "./money"'
put packages/kit/src/dates.ts <<<'export const day = 1'
put packages/kit/src/money.ts <<<'export const euro = (n: number) => n + " EUR"'
put packages/kit/src/draft.ts <<<'export const draft = 1'
put web/src/views/About.vue <<<$'<script setup lang="ts">\nimport { day } from "@app/kit"\n</script>\n<template>{{ day }}</template>'
put web/src/router.ts <<<$'export const routes = [{ path: "/", component: () => import("./views/TodoList.vue") }, { path: "/about", component: () => import("./views/About.vue") }]'
put web/src/router.test.ts <<<$'import { routes } from "./router"\nimport { test } from "vitest"\ntest("all load", async () => { for (const r of routes) await r.component() })'
put phone/package.json <<<'{"name":"phone","dependencies":{"react-native":"0.80","@app/kit":"*"},"devDependencies":{"jest":"29"},"jest":{"preset":"react-native"}}'
put phone/babel.config.js <<<$'module.exports = { plugins: [["module-resolver", { alias: { "@ui": "./src/ui" } }]] }'
put phone/src/ui/Price.ios.tsx <<<$'import { euro } from "@app/kit"\nexport const Price = () => euro(1)'
put phone/src/ui/Price.android.tsx <<<$'import { euro } from "@app/kit"\nexport const Price = () => euro(2)'
put phone/src/Home.tsx <<<$'import { Price } from "@ui/Price"\nexport const Home = () => Price()'
put phone/src/Home.test.tsx <<<$'import { Home } from "./Home"\ntest("home", () => { Home() })'
put phone/ios/Info.plist <<<'<plist/>'
step "4. a shared package and a phone"
t packages/kit/src/money.ts "Home router"
t packages/kit/src/draft.ts ""
t phone/src/ui/Price.ios.tsx Home
t phone/src/ui/Price.android.tsx Home
t phone/babel.config.js Home
t phone/ios/Info.plist ""
t web/src/views/About.vue router
t web/src/views/TodoList.vue "TodoList router"
t api/Api/Todo.cs "AppDbTests TodoApiTests"

# 5. Services in other languages, one of them on the database.
put svc/go.mod <<<$'module ex.com/svc\n\ngo 1.24'
put svc/store/store.go <<<$'package store\n\nimport "database/sql"\n\nvar DB *sql.DB'
put svc/store/store_test.go <<<$'package store\n\nimport "testing"\n\nfunc TestDB(t *testing.T) { DB.Exec("select 1") }'
put svc/clock/clock.go <<<$'package clock\n\nfunc Now() int { return 1 }'
put svc/clock/clock_test.go <<<$'package clock\n\nimport "testing"\n\nfunc TestNow(t *testing.T) { Now() }'
put db/001_init.sql <<<'create table todos (id int);'
put jobs/pyproject.toml <<<$'[project]\nname = "jobs"'
put jobs/mail.py <<<$'def send():\n    return 1'
put jobs/test_mail.py <<<$'from mail import send\n\ndef test_send():\n    assert send() == 1'
put core/Cargo.toml <<<$'[workspace]\nmembers = ["rank", "cli"]'
put core/rank/Cargo.toml <<<$'[package]\nname = "rank"'
put core/rank/src/lib.rs <<<$'pub fn rank() -> u8 { 1 }\n#[cfg(test)]\nmod tests { #[test] fn one() { assert_eq!(super::rank(), 1) } }'
put core/cli/Cargo.toml <<<$'[package]\nname = "cli"\n[dependencies]\nrank = { path = "../rank" }'
put core/cli/src/main.rs <<<$'fn main() { rank::rank(); }'
put core/cli/tests/runs.rs <<<$'#[test] fn runs() {}'
put core/cli/tests/helps.rs <<<$'#[test] fn helps() {}'
step "5. Go, Python and Rust"
t svc/clock/clock.go clock
t svc/store/store.go store
t db/001_init.sql "store AppDbTests TodoApiTests"
t jobs/mail.py test_mail
t core/rank/src/lib.rs "src runs.rs helps.rs"
t core/cli/src/main.rs "runs.rs helps.rs"
t core/cli/tests/runs.rs runs.rs
t web/src/lib/text.ts "TodoItem TodoList router"

# 6. Proofs.
put proofs/lakefile.toml <<<$'name = "proofs"\n[[lean_lib]]\nname = "Rank"'
put proofs/Rank.lean <<<$'import Rank.Base\ntheorem two : one + one = 2 := rfl'
put proofs/Rank/Base.lean <<<'def one := 1'
put proofs/Queue.tla <<<$'---- MODULE Queue ----\nEXTENDS Naturals, Lock\nVARIABLE q\n===='
put proofs/Lock.tla <<<$'---- MODULE Lock ----\nVARIABLE l\n===='
put proofs/Queue.cfg <<<'SPECIFICATION Spec'
put proofs/QueueSmall.cfg <<<'SPECIFICATION Spec'
put proofs/Lock.cfg <<<'SPECIFICATION Spec'
step "6. Lean and TLA+"
t proofs/Rank/Base.lean "Rank Base"
t proofs/Rank.lean Rank
t proofs/Lock.tla "Lock Queue QueueSmall"
t proofs/Queue.tla "Queue QueueSmall"
t proofs/QueueSmall.cfg QueueSmall
t core/rank/src/lib.rs "src runs.rs helps.rs"

# 7. A client that a build writes and Git ignores: it is followed to the files in Git that it uses.
put web/.gitignore <<<'src/gen/'
put web/src/gen/sdk.ts <<<$'import { send } from "./core"\nexport const list = () => send("/todos")'
put web/src/gen/core.ts <<<$'import { wire } from "../lib/wire"\nexport const send = (p: string) => wire(p)'
put web/src/lib/wire.ts <<<'export const wire = (p: string) => p'
put web/src/lib/alone.ts <<<'export const alone = 1'
put web/src/sdk.test.ts <<<$'import { test } from "vitest"\nimport { list } from "./gen/sdk"\ntest("sdk", () => { list() })'
step "7. a generated client"
t web/src/gen/sdk.ts sdk
t web/src/gen/core.ts sdk
t web/src/lib/wire.ts sdk
t web/src/lib/alone.ts ""

if [ $wrong = 0 ]; then echo "all $looks changes chose what they should"; else echo "$wrong of $looks wrong"; exit 1; fi
