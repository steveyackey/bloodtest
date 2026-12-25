# bloodtest

Runs only the tests that a change can reach, in Blood, Rust, Go, C#, Python and TypeScript, and the proofs in Lean and TLA+. For one repository of one language or a monorepo of all. Written in Blood.

```sh
nix profile install .        # or: nix run . -- list

bloodtest                    # run what has not passed as it now is
bloodtest watch              # and again whenever files change
bloodtest list               # what would run, and why
bloodtest run --all          # everything
bloodtest web/ api/          # only below these
bloodtest run --since main   # for CI: pass over what is as it was where the branch left main
bloodtest --e2e              # browser tests too, which are otherwise only listed
bloodtest --e2e --pick       # of those, only the ones whose requests lead to a change
bloodtest --only unit        # or integration, e2e, proof; several with commas
bloodtest graph [FILE]       # what depends on what
bloodtest graph --check      # is the graph in Git up to date?
```

In another repository's flake, add this one as an input and put `inputs.bloodtest.packages.${system}.default` into the dev shell. To work on bloodtest itself: `nix develop`, then `blood build bloodtest.main --release -o build/bloodtest`.

It exits with 0 if all is well, 1 if a test failed or gave no result, and 2 if it could not work.

## How it decides

1. Git lists the files. One whose size and times are as before is not read; one whose content the graph knows is not parsed.
2. Each file is reduced to its code hash, without comments and layout, and to the names it uses (`src/strip.blood`, `src/facts.blood`).
3. The names are resolved to files, afresh each time, as that depends on which files there are (`src/resolve.blood`).
4. A test's fingerprint covers all files it can reach. If it has passed with this fingerprint, in this worktree or another of the same clone, it is not run. So no base commit is needed, and going back to a branch runs nothing.

| Language | What is run or passed over | How it is resolved |
|---|---|---|
| TypeScript, JavaScript, Vue (vitest, vite-plus, jest, mocha, bun, `node --test`) | a test file | imports, `paths`, aliases in the settings of Vite, Jest, Babel and Metro, packages of the repository, components and composables without an import (Nuxt, unplugin), `.ios`/`.android`/`.native` files and `__mocks__` of React Native |
| Python (pytest) | a test file | imports, `conftest.py`, modules named in strings |
| C# (xunit, NUnit, MSTest, also on Microsoft.Testing.Platform) | a test file | names of types and extension methods, within the projects that the test's own refers to; an interface leads to what implements it; `WebApplicationFactory<Program>` leads to the app; EF Core, MediatR, AutoMapper, FluentValidation and controllers lead to the classes they find by themselves |
| Go | a package | imports, `go:embed` |
| Rust (`cargo test`, or nextest where `.config/nextest.toml` is) | a crate's own tests, and each file in `tests/` | `Cargo.toml`; a change to test code alone does not reach other crates |
| Blood | a package | `package.blood`; `test_deps` count for tests only |
| Lean | a module | `import`; a proof with `sorry` fails |
| TLA+ | a `.cfg` beside its module, with TLC; proofs with tlapm | `EXTENDS`, `INSTANCE` |

Comments and layout count in no language, also not between the tags of JSX or in the `<script>` of a Vue component. In a Vue `<template>` they do, and so they do in the rare file where it is not certain what is a comment. `import type` is not followed, as compiled code has none, but for `.d.ts` files, in `.vue` files and with ts-jest.

When it cannot tell, it runs more. Code that computes an import or uses reflection depends on all files of its language. A manifest or lock file reruns its language, and a file of unknown kind reruns everything. Markdown, pictures, styles and SQL count only where code names them or speaks of a database. Files without an ending in `scripts/`, `bin/` and the like, and those of a shell, count for the tests that name them, with what they read; if no test names one, for all.

A test that opens a file or lists a folder depends on that, as text. Its path is followed from `CARGO_MANIFEST_DIR`, `__dirname`, `import.meta.url` or `__file__` through what is joined to it, variables and helper functions. Temporary folders and `/proc` do not count. Where the path cannot be told, the test depends on every file; [a comment or a rule](#what-a-test-reads) can say better. A test that reads an environment variable depends on its value.

A TLA+ model that shows what goes wrong without a safeguard is meant to fail. Say so in its `.cfg`:

    \* bloodtest: must fail

### Which JavaScript files are tests

Those with the usual names, and those that the package names itself: in its `test` scripts (`mocha test/ test/acceptance/`, `node --test 'src/**/*.check.ts'`), in `.mocharc`, or in `testMatch` of Jest and `include` of Vitest. The script also gives the environment and options (`TZ=UTC`, `--require`, `--import`, `--config`).

### Unit, integration, end to end

`--only` takes one kind of test, or several: `bloodtest web/ --only unit,integration`. Paths and kinds go together.

| Kind | Which |
|---|---|
| `e2e` | Playwright's |
| `integration` | those with "integration" in their path; those that read a variable for a test's database, such as `TEST_DATABASE_URL`; Cargo's in `tests/`; those that use `WebApplicationFactory`, `TestServer`, Aspire's test host, Testcontainers or supertest, also by way of a helper |
| `proof` | Lean and TLA+ |
| `unit` | all others |

A package of Go with tests of both kinds is run for either, as a whole.

### Browser tests

Playwright's tests take long, so `bloodtest` and `watch` only list the ones that a change affects. `--e2e` runs them, also in CI: `bloodtest run --e2e --since origin/main`.

Such a test imports nothing of the application. What it depends on comes from `webServer` in `playwright.config`: `dotnet run`, `go run`, `cargo run`, Python servers, Vite, Next, Node and their like, also by way of scripts in `package.json`. For C#, that is the project and all it refers to. For Rust and Python it is all of the language.

It depends on **all code** if the settings do not tell: no `webServer`, `docker compose`, a command that is put together, or only a front end beside code that could be its back end. A comment in `playwright.config` settles it, with paths from there:

    // bloodtest: uses ../api ../shared

All tests of one application are affected together, unless `--pick` is given: then the requests that each makes are written down, and later only those run whose requests lead to a change. It is for ASP.NET so far, and [what it relies on](docs/picking-browser-tests.md) is worth reading first.

A pass counts only if Playwright started the servers itself. With `reuseExistingServer`, one that already runs may be another worktree's. Browser tests of several worktrees go one after the other, as they want the same ports.

They are started as `playwright test` with the settings alone: options in a script of `package.json`, such as `--project`, are not taken over. A back end that calls a further service which `webServer` does not start needs the comment too.

### Rules of your own

What no text shows, a `bloodtest.rules` at the root can say, one rule a line:

    # who changes what is behind the queue runs the pages of orders too
    link   web/src/orders/**   -> api/Orders/**
    # our own ways to ask and to answer
    call   web/**/*.{ts,vue}   useApi('{path}'      -> GET /api/{path}
    route  api/**/*.cs         [ApiRoute("{path}")] -> * /api/{path}

`link` takes files, folders or patterns (`*`, `**`, `{a,b}`) of any language: whoever uses the first depends on the second. `call` and `route` say how a request and its answer look here, where neither is plain ASP.NET, `fetch` or axios: `{path}` takes what stands there, spaces and the kind of quotes do not matter, and `[controller]` is filled in. These three only add, so a wrong one costs time and misses nothing. One that fits no file is reported, and `bloodtest graph` shows it where it applies.

### What a test reads

`bloodtest list` shows why a test runs. If that is `every file` for one that reads only a few, say so in it, with paths from its own folder:

    // bloodtest: reads ../../looks ../../addons/looks

It works in the comments of any language, and `reads nothing` is possible. For files that nobody wants to touch, and for data that concerns only a part of the repository, there are two more rules:

    reads  lab/scripts/leaves.py   -> looks/** addons/looks/**
    data   looks/**                -> crates/look/** web/**
    data   scripts/deploy-*        -> infra/**

Without a `data` rule, a file of unknown kind concerns all tests. With one, it concerns the code on the right and whoever uses that.

These replace a guess, unlike the other rules, so **a wrong one hides a failure**. A comment that names what is not there ends the run with 2, `list` shows the comment or rule where it decided, and `run --all` on main finds what was missed.

### Front end and back end

A change to the API's code runs the API's tests. The front end's tests run when the client they import changes, and when the answer to a request in the code they use changes its looks: `api.get('/todos/' + id)` is matched to the action behind `GET /todos/{id}`, and its attributes, its parameters and the types it names count, with the types within those. What the action does inside does not, as a test with a mock cannot see it. Routes are read from controllers, `MapGet` and its like with their groups, and FastEndpoints; for other languages by a `route` rule.

If the client is generated, generate it before `bloodtest`: a client that Git ignores counts as it is on disk. If a type of the API changed and a client that names it did not, `bloodtest` says so.

## Several worktrees and agents

Any number of worktrees can run or watch at the same time.

- Each worktree has its own `.bloodtest/`.
- What passes in one is passed over in all others where the code is the same, so a new worktree starts with nothing to run. This is kept in `bloodtest/` inside the Git folder that they share, never in a commit. A failure is not shared.
- In one worktree, one run goes at a time. A second waits, then passes over what the first has just run.
- A waiting `watch` uses no measurable CPU, as the system tells it of changes.

An agent does best with plain `bloodtest` after its edits: it ends, with an exit status. `watch` is for a person's second terminal.

Ports, databases and containers that the tests themselves use are shared as ever: give each worktree its own.

## What goes into Git

Commit `bloodtest.graph`: a line for each source file, with its hashes and the names it uses. A clone then parses nothing. Each line is tied to the content of its file, so one that is out of date is only read anew. Add this to `.gitattributes`:

    bloodtest.graph merge=union linguist-generated

`.bloodtest/` has file times and which tests passed on this machine. It ignores itself.

## In CI

```yaml
- uses: actions/checkout@v4
  with: { fetch-depth: 0 }     # --since looks for the commit where the branch began
- run: bloodtest run --since origin/main
```

`--since` trusts that the tests passed there, so run everything on main itself. Without it, and with `.bloodtest/` kept in the CI's cache, a run passes over whatever has passed in an earlier one.

## What it does not see

- Versions of tools, databases and the network. Use `run --all` after changing those.
- C# is matched by name, without Roslyn: equal names in different namespaces of the same projects count as one, which runs too much. Dependency injection that is only wired up in a file no test reaches is missed, unless an interface or base class connects the two.
- Python tests are found by the usual names (`test_*.py`); other patterns in pytest's settings are not read. `testRegex` of Jest is not read either.
- Tests of Cypress and Detox are not run; their number is said.
- TUnit runs a whole project. tlapm is written but has not been tried.

## Tests

| | |
|---|---|
| `blood test` | the parts |
| `test/grow.sh` | an application grown step by step, each file changed once, against what a person says has to run |
| `test/e2e.sh` | every language with its real tools |
| `test/dotnet.sh` | EF Core, MediatR, NUnit, xunit v3 |
| `test/vue_dotnet.sh` | Vue with automatic imports and ASP.NET in one repository |
| `test/browser.sh` | Playwright in front of a back end in C#, without a browser |
| `test/picks.sh` | Vue, ASP.NET and Playwright in Chrome: each file broken once, and each test that fails must have been picked |
| `test/ci.sh` | `--since`, `watch`, interrupted runs |
| `test/worktrees.sh` | ten worktrees that watch at once, two runs in one |
| `nix flake check` | the package, `grow.sh`, `ci.sh` and `worktrees.sh`, on Linux too |

Those with real tools need `nix develop` and the network.
