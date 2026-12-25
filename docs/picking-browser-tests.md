# Picking single browser tests

`bloodtest --e2e --pick`. Off unless asked for, until it has missed nothing on several real applications: `test/picks.sh` checks a small one.

## How it goes

1. **While tests run, their requests are written down** for each test file: from the browser, from Playwright's `request`, and from Node in the test itself. Nothing is added to the application or to the tests; a file is loaded into Playwright's processes (`src/picks.blood`). `bloodtest graph web/e2e/x.spec.ts` shows them.
2. **When it passes, a print is kept** of all that can matter to it, given those requests.
3. **The next time, that print is made again from the code as it is now.** If it is the same, the test is passed over. The requests hold as long as nothing they came from has changed.

A request is matched to its routes in ASP.NET (`[Route]`, `MapGet` and its like, FastEndpoints, or a `route` rule), and the graph for C# leads on: controller > service > repository.

| What changed | What runs |
|---|---|
| What a route leads to | the tests that ask for it |
| The test, or what it imports | that test |
| What only routes lead to that no test asked for | nothing |
| `Program.cs` and all that no route leads to: middleware, filters, services in the background, set-up, migrations, with what they use | all |
| The front end, settings, SQL, manifests | all |
| A route comes, goes or takes other parameters; a constructor asks for something else, as then the program may not start | all |

It does not pick, says why, and runs all that are affected, if

- a request fits no route that is known,
- several programs of C# are behind the tests, as they can ask each other unseen,
- code finds other code in ways that are not read (other than controllers, handlers and the like),
- a test does what no request shows: starts a program, opens a socket.

A route of which only a part can be read counts for every request that it may fit.

## What it relies on

- **Tests that stand by themselves.** If one leaves data for another, picking some of them changes the result, as running one by hand does.
- **Requests go to this machine.** What other hosts answer is no part of the code.
- Only a pass against servers that Playwright started itself is kept.

What was written down lies in `.bloodtest/` and is shared by the worktrees of a clone. In CI, keep `.bloodtest/` in the cache; without it all affected tests run.

## Not there yet

- Which files of the front end a test runs. Chromium's coverage could tell; until then each counts for all.
- Routes of other languages by themselves. Express, FastAPI and Go need `route` rules, and their code counts as a whole.
- Checks on large real applications. As a net below, run all browser tests on main.
