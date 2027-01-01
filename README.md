# bloodtest

Runs only the tests that a change can reach, in Blood, Rust, Go, C#, Python and TypeScript, and the proofs in Lean and TLA+. For one repository of one language or a monorepo of all. Written in Blood.

```sh
curl -fsSL https://raw.githubusercontent.com/steveyackey/bloodtest/main/install.sh | sh
cd any/repository

bloodtest                    # run what has not passed as it now is
bloodtest watch              # and again whenever files change
bloodtest list               # what would run, and why
bloodtest run --all          # everything
bloodtest web/ api/          # only below these
bloodtest run --since main   # for CI: pass over what is as it was where the branch left main
bloodtest run --shard 1/2    # for CI: the part of the first of two machines
bloodtest run --since main --audit   # run everything, and say which failures would not have been picked
bloodtest --install          # first install packages of JavaScript that are missing
bloodtest --timeout 60       # the limit for a test, in seconds
bloodtest list --summary     # a line for each tool; --json for programs
bloodtest --e2e              # browser tests too, which are otherwise only listed
bloodtest --e2e --pick       # of those, only the ones whose requests lead to a change
bloodtest --only unit        # or integration, e2e, proof; several with commas
bloodtest graph [FILE]       # what depends on what
bloodtest graph --check      # is the graph in Git up to date?
bloodtest update             # put the newest release in its place; --check only looks
```

[install.sh](install.sh) puts one program into `~/.local/bin` (or `BLOODTEST_DIR`), for macOS on Apple chips and Linux on x86-64 and arm64, after comparing it with the checksum of the release. `BLOODTEST_VERSION=0.2.0` takes that one. With Nix: `nix profile install github:steveyackey/bloodtest`.

On Windows, in PowerShell: `irm https://raw.githubusercontent.com/steveyackey/bloodtest/main/install.ps1 | iex`. That puts it into `%LOCALAPPDATA%\Programs\bloodtest` and that folder into your PATH. It is for x86-64 and new. Every language but Lean and TLA+ is tested there. Rust tests also run again when only their source and not the program they make has changed.

There is nothing to set up. It finds the tests by the names and settings that their own tools go by, and starts each tool as the project means it:

- **Python** runs in the project's `uv.lock`, `poetry.lock` or `.venv`. Without one, uv brings what `pyproject.toml` or `requirements.txt` names, into its own cache. Folders whose modules have the same names run apart.
- **JavaScript** runs with the tool in `node_modules`. If packages are not installed, those tests are listed as not run, with the command that mends it; `--install` runs that command, with the version of pnpm that the project names. Packages of the same repository that others use as built (`dist/`) are built first whenever their code has changed.
- **Blood** packages of the lock file that are not on this machine yet are fetched, as Cargo and Go do by themselves.
- **Tools that only the repository's flake has**: outside of its shell, bloodtest starts itself again in `nix develop`.

What a test needs beyond that has to be there: a test that starts containers fails without Docker.

In another repository's flake, add this one as an input and put `inputs.bloodtest.packages.${system}.default` into the dev shell. To work on bloodtest itself: `nix develop`, then `blood build bloodtest.main --release -o build/bloodtest`.

Commit messages follow [Conventional Commits](https://www.conventionalcommits.org), as the [changelog](CHANGELOG.md) and the next version come from them; `nix develop` sets up a hook that checks this, and so does CI. For a release: `scripts/release`, then push the commit it makes.

Start it in any folder of the repository. Paths are relative to where you stand; without one it is about the whole repository, and `bloodtest .` is about the folder you are in.

It exits with 0 if all is well, 1 if a test failed or gave no result, and 2 if it could not work. A path without any tests is such a case, so that a typing error does not look like success.

What a failed run printed is kept in `.bloodtest/said/` until the next run, and its path is said. (On a terminal, tools that write there themselves are not recorded.)

## How it decides

1. Git lists the files. One whose size and times are as before is not read; one whose content the graph knows is not parsed.
2. Each file is reduced to its code hash, without comments and layout, and to the names it uses (`src/strip.blood`, `src/facts.blood`).
3. The names are resolved to files, afresh each time, as that depends on which files there are (`src/resolve.blood`).
4. A test's fingerprint covers all files it can reach. If it has passed with this fingerprint, in this worktree or another of the same clone, it is not run. So no base commit is needed, and going back to a branch runs nothing.

| Language | What is run or passed over | How it is resolved |
|---|---|---|
| TypeScript, JavaScript, Vue (vitest, vite-plus, jest, mocha, bun, `node --test`) | a test file | imports, `paths`, aliases in the settings of Vite, Jest, Babel and Metro, packages of the repository, components and composables without an import (Nuxt, unplugin), `.ios`/`.android`/`.native` files and `__mocks__` of React Native |
| Python (pytest) | a test file | imports, `conftest.py`, modules named in strings, and those that settings name: `-p` of pytest, `INSTALLED_APPS` of Django, entry points and scripts of a package |
| C# (xunit, NUnit, MSTest, also on Microsoft.Testing.Platform) | a test file | names of types and extension methods, within the projects that the test's own refers to and the namespaces that the file can name; an interface leads to what implements it; `WebApplicationFactory<Program>` leads to the app; EF Core, MediatR, AutoMapper, FluentValidation and controllers lead to the classes they find by themselves |
| Go | a package | imports, `go:embed` |
| Rust (`cargo test`, or nextest where `.config/nextest.toml` is) | a crate's own tests, and each file in `tests/` | `Cargo.toml`; a change to test code alone does not reach other crates |
| Blood | a package | `package.blood`; `test_deps` count for tests only. Of another package only the functions, types and constants count that the code leads to, by their names |
| Lean | a module | `import`; a proof with `sorry` fails |
| TLA+ | a `.cfg` beside its module, with TLC; proofs with tlapm | `EXTENDS`, `INSTANCE` |

Comments and layout count in no language, also not between the tags of JSX or in the `<script>` of a Vue component. In a Vue `<template>` they do, and so they do in the rare file where it is not certain what is a comment. `import type` is not followed, as compiled code has none, but for `.d.ts` files, in `.vue` files and with ts-jest.

When it cannot tell, it runs more. Code that computes an import or uses reflection depends on all files of its language; in C#, reflection on its own assembly only on those of its project and of what that refers to, and `typeof(Order).Assembly` only on those of the project of `Order` and of what that refers to. Tests that reflection finds count by their own text, not by what they use. A page or resource (`.razor`, `.cshtml`, `.resx`) counts for the tests that use code of its project, name the component, or start the app. A C# file in no project counts only as text. A manifest or lock file reruns its language, so another version of a package runs all that use it; a `.csproj` counts only for its project and those that refer to it, and a `Directory.*.props` for the projects below it. A file that a C# project takes in as a resource, or copies, counts for the code of that project and its neighbours that reads files. A script or program of the repository counts, with what it imports, for the tests that start it. A file of unknown kind reruns everything. Markdown, pictures, styles and SQL count only where code names them or speaks of a database. Files without an ending in `scripts/`, `bin/` and the like, and those of a shell, count for the tests that name them, with what they read; if no test names one, for all.

A test that opens a file or lists a folder depends on that, as text. Its path is followed from `CARGO_MANIFEST_DIR`, `__dirname`, `import.meta.url` or `__file__` through what is joined to it, variables and helper functions; in C#, a listed folder from the loop that goes up to `App.sln` or `.git`, within one file. `/proc` does not count, nor do temporary folders, except in Blood. Where the path cannot be told, the test depends on every file; [a comment or a rule](#what-a-test-reads) can say better. A test that reads an environment variable depends on its value, and every test on the version of its tool: Blood, `rustc`, Go, .NET, Node, Bun, Python, Lean or Java.

A `.cfg` is a check of the module beside it whose name it begins with, the longest if there are several: `Lock.cfg` and `LockSmall.cfg` are of `Lock.tla`. If it needs names that this module does not define (`Limit <- MCLimit`), it is of a module there that extends it and does. A comment settles it: `\* bloodtest: module MC_Lock`.

A TLA+ model that shows what goes wrong without a safeguard is meant to fail. Say so in its `.cfg`:

    \* bloodtest: must fail

### Which JavaScript files are tests

Those with the usual names, and those that the package names itself: in its `test` scripts (`mocha test/ test/acceptance/`, `node --test 'src/**/*.check.ts'`), in `.mocharc`, or in `testMatch` of Jest. For Vitest, `include` decides alone and `exclude` takes files off, as long as they are plain lists in the package's own settings; `bloodtest list` says so if that leaves out files with the usual names. Where they are not (several projects, a list that code puts together), the usual names count too. The script also gives the environment and options (`TZ=UTC`, `--require`, `--import`, `--config`).

### Unit, integration, end to end

`--only` takes one kind of test, or several: `bloodtest web/ --only unit,integration`. Paths and kinds go together.

| Kind | Which |
|---|---|
| `e2e` | Playwright's; those of .NET and Python that use Playwright or Selenium, themselves, by way of a helper among the tests or, in C#, by a base class of another project, or that take the `page` fixture of pytest-playwright |
| `integration` | those with "integration" in their path; those that read a variable for a test's database, such as `TEST_DATABASE_URL`; Cargo's in `tests/`; those that use `WebApplicationFactory`, `TestServer`, Aspire's test host, Testcontainers or supertest, also by way of a helper |
| `proof` | Lean and TLA+ |
| `unit` | all others |

A package of Go with tests of both kinds is run for either, as a whole.

### Browser tests

Tests of the kind `e2e` take long, so `bloodtest` and `watch` only list the ones that a change affects. `--e2e` runs them, also in CI: `bloodtest run --e2e --since origin/main`.

Those of Python depend on all code, as nothing in them says which application they open, and those of .NET on the web app, as said below. One of `@playwright/test` imports nothing of the application. What it depends on comes from `webServer` in `playwright.config`: `dotnet run`, `go run`, `cargo run`, Python servers, Vite, Next, Node and their like, also by way of scripts in `package.json`. For C#, that is the project and all it refers to. For Rust and Python it is all of the language.

It depends on **all code** if the settings do not tell: no `webServer`, `docker compose`, a command of which code puts together what it starts, or only a front end beside code that could be its back end. A comment in `playwright.config` settles it, with paths from there:

    // bloodtest: uses ../api ../shared

A template such as `` `dotnet run --project ../api -- --port ${port}` `` does tell: a value for a port or the like, and what stands behind `--`, do not matter.

A browser test in C# often names nothing of the application it opens. If its project refers to web apps it counts for those, and otherwise for every web app here; a front end in a folder of its own counts too, unless the app has pages itself.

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

It works in the comments of any language, and `reads nothing` is possible. In Blood, `nothing` also settles names, styles and SQL: `README.md` in a list of names is then no page of the repository. So do not say it of a file that gives such a name to another one to open. A Blood test that lists its own temporary folder runs at every change unless it says `reads nothing`. Say that only if nothing of the repository is copied or linked there. For files that nobody wants to touch, and for data that concerns only a part of the repository, there are two more rules:

    reads  lab/scripts/leaves.py   -> looks/** addons/looks/**
    data   looks/**                -> crates/look/** web/**
    data   scripts/deploy-*        -> infra/**
    finds  src/Tasks/Runner.cs     -> src/**/*Task.cs

`finds` is for code that looks for types by reflection, which otherwise depends on all code that it can get at. It names all that such a file can find. Who only knows the interface of a class on the right then no longer depends on that class.

Without a `data` rule, a file of unknown kind concerns all tests. With one, it concerns the code on the right and whoever uses that.

These replace a guess, unlike the other rules, so **a wrong one hides a failure**. A comment that names what is not there ends the run with 2, `list` shows the comment or rule where it decided, and `run --all` on main finds what was missed.

What a test really reads can be measured:

    bloodtest reads                 # all tests, one by one, so this takes a while
    bloodtest reads scripts tests/looks.rs

It runs each test alone and looks which files of the repository were read meanwhile, by the test or by anything it started. A file that the graph does not link to the test is named, and the exit status is then 1: this is a test that picking could miss, and a `link` rule mends it. Where the graph had only a wide guess, a narrower `reads` rule is printed. Look at such a rule before you take it: it says what was read this time, on this machine. A guess can also come from a file further on, so a second run may print more. On Linux and macOS it goes by the times of reading, so it needs a file system that keeps them (not one mounted with `noatime`). On Windows it goes by locks that end when somebody opens a file, so a file that was opened counts as read, and one that another program has open is not watched, which it then says.

### Where tests run, and which do not

Blood runs its tests in the folder of the workspace. Where they look for files from another one, or cannot run on any machine as they stand in the repository, two rules say so:

    runs   {src,bench}/**          -> src
    skip   probes/with-rust/**

`runs` goes by the folder of the package, and its right side is the one folder that the tests start in. `skip` goes by what `bloodtest list` calls a test, in any language: it is then neither run nor listed, which a run and `list` say. A Blood package that is left out counts whole for those that use it, as one without tests does.

### Front end and back end

A change to the API's code runs the API's tests. The front end's tests run when the client they import changes, and when the answer to a request in the code they use changes its looks: `api.get('/todos/' + id)` is matched to the action behind `GET /todos/{id}`, and its attributes, its parameters and the types it names count, with the types within those. What the action does inside does not, as a test with a mock cannot see it. Routes are read from controllers, `MapGet` and its like with their groups, and FastEndpoints; for other languages by a `route` rule.

If the client is generated, generate it before `bloodtest`: a client that Git ignores counts as it is on disk. If a type of the API changed and a client that names it did not, `bloodtest` says so.

### How tests are run

**No test ran.** A tool can end well without running what it was given: all tests of a file are skipped or `[Explicit]`, a build tag leaves them out, or its settings do. That is not a pass. It is listed as "ran no test", does not make the run fail, and is tried again when something changes. bloodtest can tell for Vitest, Jest, Mocha, Bun, pytest, Go, VSTest and Playwright; `cargo test`, `node --test` and some frameworks on Microsoft.Testing.Platform do not say which files ran, so there the end of the call counts.

**Limits.** `--timeout SEC` is for one test, where the tool knows such a limit: Vitest, Jest, Mocha, Bun, Playwright, Go, nextest, VSTest and Blood. For the others (pytest, `cargo test`, `node --test`, Lean, TLA+) a whole call may take that long for each file or crate in it, with what it builds. What took too long is listed as "timed out". Without the option the tools' own limits hold, but for Blood, where it is 120 s instead of 30, as a good test can miss that on a busy machine.

**Signals.** A tool that was ended by a signal has said nothing about the tests: they have "no result" and run again. Signal 9 is mostly the system, out of memory.

**What is left behind.** Each tool runs in a session of its own. When `bloodtest` is interrupted it ends them, and the test programs that Blood 0.0.22 would leave running for ever. If `bloodtest` itself is killed, the next run in the checkout does it. Descriptors that whoever started `bloodtest` left open are not passed on.

**Rust** is picked by the program, too. After an edit Cargo builds the tests that the graph names, and those whose program came out as it was when it passed, with the same data, do not run again: so an edit of one function runs the tests that hold it, and a comment mostly runs none. What only debuggers and linkers read does not count. The programs of the test's own crate do, as it may start them. `--all` runs them all the same. It takes Cargo's `runner`, so where a repository or `~/.cargo` sets one, and for crates with examples in comments, it is left out.

**.NET** is picked by the method. After an edit the test project is built, and a small reader looks up in the compiled code what each test class can reach: the methods it calls, what those call, and every class that is made or handed on along the way. A class whose reachable code and data are as they were when it passed does not run again, so an edit of one method in a file that everything uses runs the tests that get to it. Where the code looks through whole assemblies, or uses a library that may (ASP.NET, EF Core and any other that is not known to leave that alone), it counts as reaching everything, and nothing is saved. It needs the SDK of .NET 8 or later. The reader is built once, into `~/.cache/bloodtest`. Not seen is a class that only a setting names as text.

**Blood** runs package by package, side by side, as many as three quarters of the cores and the free memory allow (2.4 GB for each); `--jobs N` sets it. Each has its own store in `~/.cache/bloodtest/stores/`, up to 16 GB together for a checkout, or `BLOODTEST_STORES_GB`. What does not fit, or leaves less than 10 GB on the disk, is dropped as soon as its package is done, and the stores of a checkout that was deleted go with the next run in any other. If you set `BLOODTEST_STORES_GB`, only that limit counts, and the 10 GB no longer do.

**What has to compile.** For a test Blood since 0.0.30 compiles only what it uses, so a function that no test calls could be broken and all pass. Therefore `blood check` goes first, over the whole workspace: a package that does not compile fails and is not tested, and one without tests that the workspace names is listed as `blood check`. An error in a package that is not to run stands in nobody's way, and the end of the run says that there is one. A package with others in its folder fails with them, as `blood check` of it covers them. It takes a few seconds after an edit, as its store is kept too. In CI only what is to run is checked.

Of the packages that a package uses, only what it can reach counts, as Blood compiles nothing else for its tests. Blood has no imports, so whatever is used is called by its name: bloodtest follows the names from all code of the package through the functions, types and constants of the others. What nobody names counts with its type (an `impl`, a `layer`), and what is called from C always does. What is broken elsewhere in a package is for its own tests to find, so one without tests counts whole. So does a package with a file that bloodtest does not understand.

Blood before 0.0.24 can run old code from its store: after `g(a, b)` became `g(b, a)`, with two values of one type, the test may run what was there before. So there a test that fails with a store in use is run again from nothing before it is said to have failed. With any version a pass counts for everybody only if the store was empty. One with a store in use counts in this checkout alone, not in other worktrees and not in CI. `bloodtest --fresh` runs those from nothing; with `CI` set, that is always so.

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

`.bloodtest/` has file times, which tests passed on this machine and how long they took. It ignores itself.

## In CI

```yaml
- uses: actions/checkout@v4
  with: { fetch-depth: 0 }     # --since looks for the commit where the branch began
- run: bloodtest run --since origin/main
```

`--since` trusts that the tests passed there, so run everything on main itself. Without it, and with `.bloodtest/` kept in the CI's cache, a run passes over whatever has passed in an earlier one.

Two machines or more can share the work:

```yaml
strategy: { matrix: { part: [1, 2] } }
steps:
  - run: bloodtest run --all --shard ${{ matrix.part }}/2
```

What belongs to which part depends on the commit alone, so together they run everything, whatever each has in its cache. `bloodtest times` writes how long things took here into `bloodtest.times`; commit it now and then, and the parts take about equally long. `bloodtest list --json` says beforehand what would run, with tool, kind and time, for a job that starts others.

**CI should not choose by bloodtest alone yet.** Let it run everything and say what it would have done:

    bloodtest run --since origin/main --audit

This runs all tests, and ends with how many would have been picked and with each failure that would have been missed; on GitHub that is a warning at the run. Without surprises for a while, take `--audit` away on branches and keep running everything on main.

What was tried so far: in real repositories, one operator, number, string or constant at a time was changed at random, about one in five of them in data files. All tests ran, and each file of tests (or crate, or package) that now failed had to be among those picked beforehand.

| | Changes | That broke tests | Failures | Picked, of all | Failures not picked |
|---|---|---|---|---|---|
| TypeScript, Vue (4 repositories) | 200 | 32 | 119 | 31 % | 0 |
| Go (3) | 103 | 23 | 68 | 39 % | 0 |
| Python (1, small) | 100 | 18 | 26 | 57 % | 0 |
| C# (2) | 85 | 31 | 164 | 60 % | 0 |
| Rust (2) | 169 | 34 | 47 | 63 % | 0 |
| Blood (1) | 71 | 49 | 71 | 65 % | 0 |

This does not show that nothing can be missed: most changes broke nothing, and Rust was tried only with crates that build on a Mac. How much is picked depends on the code: where everything goes through one file that exports all, everything is picked. For Rust and C# fewer run than are picked, as programs and classes that come out the same are passed over.

Before that, old commits of one large repository were put back under their later tests, in Vitest and pytest: of 59 commits, 43 files of tests changed their outcome, and all of them had been picked.

## What it does not see

- Databases, the network, and versions of tools other than those named above. Use `run --all` after changing those.
- C# is matched by name and namespace, without Roslyn: where it is not certain which namespaces a file can name, equal names count as one, which runs too much. Dependency injection that is only wired up in a file no test reaches is missed, unless the test asks the container for the type (`GetRequiredService<IStore>()`), or no file is seen to make the class and an interface or base class connects the two. A class among the tests that stands in for one of the app counts for the tests and set-ups that name it.
- Tests with unusual names are found through `python_files` of pytest and through `testMatch` and `testRegex` of Jest, in JSON or in `testMatch` of `jest.config.*`. A `testRegex` in a JavaScript file, or one with lookaheads or `{n}`, is not read.
- Tests of Cypress and Detox are not run; their number is said.
- TUnit runs a whole project. tlapm is written but has not been tried.

## Tests

| | |
|---|---|
| `test/fast.sh` | after each change, in seconds: `blood test`, and `test/breaks.py`, which puts known breaks into real repositories and sees that what fails there is picked. Which tests fail was recorded once (`test/breaks/`), so nothing of them is built |
| `blood test` | the parts |
| `test/grow.sh` | an application grown step by step, each file changed once, against what a person says has to run |
| `test/e2e.sh` | every language with its real tools |
| `test/unrun.sh` | tests that a tool leaves out, and which kind a test is |
| `test/projects.sh` | projects of .NET that refer to each other, each broken in turn: what fails in a run of all has to have been picked |
| `test/packages.sh` | another version of a package, in each language |
| `test/dotnet.sh` | EF Core, MediatR, NUnit, xunit v3 |
| `test/vue_dotnet.sh` | Vue with automatic imports and ASP.NET in one repository |
| `test/browser.sh` | Playwright in front of a back end in C#, without a browser |
| `test/picks.sh` | Vue, ASP.NET and Playwright in Chrome: each file broken once, and each test that fails must have been picked |
| `test/blood.sh` | Blood packages side by side, their stores, what one reaches in another, rules, limits, signals, what killed runs leave, and shards |
| `test/ci.sh` | `--since`, `watch`, interrupted runs |
| `test/same.sh` | Rust: programs that are as they were when they passed |
| `test/dropin.sh` | repositories as they are after a clone: packages missing or not built, modules with the same name, tools only in the flake |
| `test/reach.sh` | .NET: test classes that reach only code that is as it was |
| `test/reads.sh` | `bloodtest reads` |
| `test/worktrees.sh` | ten worktrees that watch at once, two runs in one |
| `nix flake check` | the package, the program of a release, `grow.sh`, `ci.sh`, `worktrees.sh` and `blood.sh`, on Linux too |

Those with real tools need `nix develop` and the network.

## License

[MIT](LICENSE)
