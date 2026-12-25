# Picking single browser tests

Not built. This says what it would take.

## Now

`bloodtest` knows what an application is made of: `webServer` in `playwright.config` names the commands that start it, and those lead to projects, packages and files. A change to one of these files affects **all** browser tests of that application, as nothing says which test needs which file. A repository that only `/todos` uses reruns the tests of `/login` too.

The imports of a browser test cannot tell more. It knows an address and some text on a page. So what a test uses has to be **watched while it runs**, and remembered.

## What to remember

For each test file, at its last pass:

1. **The requests it made**: method and path, from the browser and from Playwright's `request`. Playwright can report these without any change to the application, by a fixture or by its trace.
2. **The code each request ran.** There are two ways to know:

| | How | Finds | Costs |
|---|---|---|---|
| **A. By reading** | Match `GET /todos` to its route (`[Route]`, `MapGet`), then follow the graph that is there already: controller > service > repository | what the code names | A reader of routes for each framework. No change to the application |
| **B. By watching** | Playwright sends a header with the test's name on each request; the application notes for each request which files ran, by a tracer or by coverage | what really ran, also through reflection and queues | A hook in each application. Coverage is counted for a whole process, so tests have to run one at a time while it is recorded |

3. **The code of the front end that ran**: Chromium's coverage (`page.coverage`) with source maps gives files. Without it, all of the front end counts for each test.

A is the one to start with. It needs nothing from the application, and the graph for C# has the hard part: from a controller through interfaces to what implements them.

## From Vue to .NET, without running anything

The same matching of routes also works from the source of the front end: `api.get('/todos/' + id)` in a composable is `GET /todos/{id}`, and that is an action of a controller. This gives links from a front end file to a controller. What may follow such a link depends on the test:

| Test | Follows the link to | Because |
|---|---|---|
| Browser test | all the code behind the route | it runs that code |
| Unit test of a component, with the network replaced by a mock | nothing by itself: the mock answers, whatever the back end does | a change in a repository cannot make it fail |
| A check of the contract (types or a client generated from OpenAPI) | the route and the types it takes and gives, not the code within | only a changed shape can break it |

Calls to an address that is put together, or with a base address from settings, cannot always be read. For browser tests the recorded requests fill that gap; a call that neither can match counts for all.

## When the record may be trusted

A record says what a test used **then**. A change can make it use something else, so a test may only be passed over if the change cannot have done that:

| What changed | What runs |
|---|---|
| A file that the record of some tests has | those tests |
| The test itself, or a helper it imports | that test |
| A file that no record has, and that is reached only by routes no test asked for | nothing |
| What every request goes through: `Program.cs`, middleware, filters, dependency injection, settings, migrations, the `DbContext`, the layout and router of the front end | all |
| A new or changed route, as it may now answer in place of another | all |
| A route that could not be matched, a request to an address that is not ours, code that finds other code in ways that are not read | all |
| Nothing recorded yet, or the test failed last time | that test |

Two things follow no request and need a rule of their own: work in the background (queues, timers) counts for all tests, and so does data that one test leaves for another. If tests share a database and depend on their order, picking some of them changes the result.

## Where the record lives

- It is made by running, so it is not like `bloodtest.graph`, which can be made again from the files at any time.
- CI runs all browser tests on main and writes it. A line for each test, sorted, with the fingerprint of the application it was made with.
- In Git it makes noise in each commit; as a CI artifact, a new clone has to fetch it. Better an artifact, and without it all tests run.

## How to know that it is right

As for the other languages: break one file at a time, run all browser tests, and count those that fail and were not picked. That number has to be 0, for some real applications, before this is on without being asked for. And all tests still run on main, now and then, as a net below.

## Order of work

1. Record requests for each test, and show them in `bloodtest graph`. Useful by itself.
2. Routes of ASP.NET to controllers and handlers; everything that is not certain counts for all tests.
3. The break check on real applications.
4. Coverage of the front end.
5. Routes of Express, FastAPI and Go. Way B only where reading is not enough.
