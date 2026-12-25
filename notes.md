# What would make bloodtest better

From a trial on scoot (branch `feat/scootbar-blood`, 2026-12-25) with bloodtest `37e0501`:
6,399 files and 314 things to test (139 Rust, 118 lab, 28 Blood, 23 pytest, 5 TLA+, 1 Lean).
Places in the code are those of `1729f30` with the edits then in the working tree.

Picking is fast: 0.55 s the first time, 0.35 s after an edit. What costs time is what it picks:

| One line changed in | Picked, of 314 |
|---|---|
| a docs page (Markdown) | 26 |
| a Blood app | 24 |
| a comment in Blood's compositor | 25 |
| the Rust launcher | 44 |
| the Rust compositor | 82 |
| a comment in the Rust compositor | 75 |
| `looks/linen/look.toml`, a shell script, or `flake.nix` | all 314 |

## 1. Let a test say what it reads

About 23 tests run after every edit, whatever it was: 1 Blood package, 5 of Rust, 10 of
pytest, 7 of the lab. They are taken to read every file. Mostly they list one known folder:

- `crates/scoot-look/tests/shipped.rs` lists `looks/`
- `crates/scootlock/tests/shots.rs` lists `addons/looks/` and a folder of its own
- `crates/scootbar/tests/exec.rs` lists `/proc` and a temporary folder
- `lab/tests/lock.test.ts` and `anchors.test.ts` list the looks
- `blood/scoot/dress_tests.blood` works in a temporary folder

The Rust ones, for example: `env!("CARGO_MANIFEST_DIR")` with a `..`, in a file that
also lists a folder, gives `!everything` (`src/facts.blood`, about line 744).

**Do first:** a comment, like the one that `playwright.config` has already:

    // bloodtest: reads ../../looks ../../addons/looks

It *replaces* the guess for that file. `bloodtest.rules` cannot do this today, as a rule only adds.
A `reads` line there would serve files that nobody wants to touch:

    reads  crates/scoot-look/tests/shipped.rs  -> looks/**

A wrong one can hide a failure, unlike every other rule. So: refuse a path that does not exist,
show in `list` that the comment decided, and let `run --all` stay the check on main.

**Then guess better,** so that fewer need the comment:

- follow `CARGO_MANIFEST_DIR` + `join("..")` + `join("looks")` to `looks/`, also through a
  helper such as `looks_dir()`
- a folder under `/proc`, `temp_dir()`, `mkdtemp` or Blood's `TempDir` is not in the repository

## 2. Let a repository say who its data files concern

A `.toml` look or a script without an ending "may matter to every language" (`SHARED_DATA`
in `src/resolve.blood`), so one color in one look runs all 314. A rule that narrows it:

    data  looks/**          -> crates/scoot-look/** lab/** blood/**
    data  scripts/blood-*   -> blood/**

Without a rule it stays as it is: everything. For shell scripts there may be no need of one:
run the tests that name the script, and everything only if no test does.

`flake.nix` and `flake.lock` run everything too. That is right for a new nixpkgs, and too much
for a comment: leave comments out of Nix files, as in code.

## 3. A comment should run nothing, also in Rust and Blood

The comment in the Rust compositor picked 75, nearly as many as code did (82). Every one of the
75 is there because its test might read the file as *text*:

| Why | How many |
|---|---|
| `text below crates/scoot`: a test that lists a folder of its crate | 45 of Rust |
| `every file` | 23: 10 of pytest, 7 of the lab, 5 of Rust, 1 of Blood |
| `text below crates` | 7 of pytest |

That is right for `include_str!` of that file, and wrong for a test that lists a temporary
folder or its fixtures. Both parts of 1 help here: the first row needs the better guess most,
as nobody wants to write 45 comments.

## 4. Do not believe a pass of Blood 0.0.22 too easily

Blood 0.0.22 can run **old code** from its store: after an edit that swaps two things of one
type, `g(a, b)` for `g(b, a)`, it kept the old machine code and the test passed.
scoot's `blood/bench/cache-order.sh` shows it. bloodtest calls plain `blood test`
(`src/run.blood`, line 227), notes the pass, and shares it with all worktrees.

Until Blood is fixed:

- give `blood test` an empty `BLOOD_DB` for a package whose code changed, and note only such a pass, or
- note a pass from a warm store as "for this desk", never share it, and never use it in CI

scoot's `scripts/blood-test` does the first by hand. With this, bloodtest could replace it.

## 5. Blood: run packages side by side

One `blood test` goes through the packages one after the other. In scoot, groups side by side,
each with its own `BLOOD_DB`, bring everything from nothing to about 60 s on 12 cores. Two things to know:

- a store that a *group* of packages filled is of little use for one of them alone: Blood
  checks that one anew each time. A store of its own took an edit of `scootlaunch` from
  9-10 s to 3 s
- a group takes up to 1.2 GB of memory from nothing, so count by free memory, not only by cores

## 6. End what a cut-off run leaves behind

When `blood test` is killed while a test loops for ever, the test program goes on alone, at
full speed (`/tmp/.k2-cohort.*/cohort.bin`). In scoot 20 of them had piled up in 2.5 hours,
and kept most of nine cores busy. `watch`, which starts runs again and again, could be prone to this. I did
not try whether it is.

Mark a run by an environment variable, and at its end stop the test programs that carry it.

## 7. What scoot's own runner does and bloodtest does not

`scripts/blood-test` and `scripts/blood-fresh` in scoot. Each is there because its lack once
gave a wrong answer or cost time:

- **The tool is part of the fingerprint.** A new Blood, or a new `rustc`, makes every kept pass
  worthless. The README says to use `run --all` then; nobody remembers. Add the tool's hash or
  version, the system, and for Blood `package.lock`.
- **A large package in parts.** Blood runs a package as one. scoot's compositor has 640 tests, so
  its test files are two groups side by side, each with its own store, and one that passed is
  left out by itself.
- **Half of the work on each of two machines:** `--half 1` and `--half 2`. For CI
  `--shard 1/2`, divided by how long things took last time.
- **Descriptors that are not the test's.** GitHub's runner leaves four open, and tests that count
  their own then fail there only. Close all but 0, 1 and 2 before a test starts.
- **What a failed run said is kept in a file,** and its path is printed.
- **A run ended by a signal is no verdict.** 9 is mostly the kernel, out of memory: say so
  instead of "failed".
- **"No test ran" is an error** when tests were asked for by name.
- **A limit of 120 s, not Blood's 30 s.** It is for what hangs; on a busy machine 30 s failed
  a good test.

It has already: edits during a run are noticed, variables that a test reads count, and
passes are shared by worktrees. scoot's runner has no such sharing.

## 8. Small things

- **A time limit for a test,** and a pass or fail that says "timed out" apart from "failed".
- **`list --summary`:** one line per language. 314 lines are too many to read.
- **`list --json`,** so that a CI job can choose its machines by what is picked.
- **How long each took last time,** in `.bloodtest/`: start the longest first, and say in
  `list` how long it will take.
- **A license file.** There is none, and scoot's flake now takes bloodtest in.

## How to tell that it worked

The same trial again. Wanted, of 314:

| One line changed in | Now | Wanted |
|---|---|---|
| a docs page | 26 | those that read docs, a handful |
| a Blood app | 24 | 1 to 3 |
| any comment | 25 to 75 | 0, or those that read that file as text |
| one look | 314 | those that read looks |

And a check that nothing is missed: for some thirty old commits, run everything, and see that each
test that failed had been picked. Until that holds, CI should not choose by bloodtest alone.
