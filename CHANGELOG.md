## 0.5.5 (2026-12-30)

### Fixed

- Names in a Blood file that reads nothing are only names (#59)

## 0.5.4 (2026-12-27)

### Fixed

- A C# project is for tests by its tools, not by letters in a file name
- A message that says appsettings reads no settings
- Attributes, usings of a project file and generators of C# are links
- Files that a C# project takes in count, whatever their kind
- A test counts for the scripts and programs that it starts
- Modules that only settings of Python name count
- Snapshots and cases of Rust and Go count for their tests
- Tests in the code itself are run by Vitest
- More of what C#, Python and Vitest take in without an import counts

### Faster

- A name in C# means only a class of a namespace that is seen
- A C# project file counts for who builds it

## 0.5.3 (2026-12-27)

### Fixed

- Browser tests of Python count for all code

## 0.5.2 (2026-12-27)

### Fixed

- The settings of an app run the C# tests that can see it
- C# browser tests that refer to no web app count for all of them
- More ways of C# to an app and its settings count

## 0.5.1 (2026-12-27)

### Fixed

- A helper that gives a stand-in asks no container
- Code of a C# app that asks a container does not reach all that can be in it
- A C# type within a handler is not known to all that say its name
- C# in a folder with a dot is in no project
- A word in a C# string is no use of the class with its name
- What looks like no use in C# but is one still counts

### Faster

- A long string in C# is looked through once

## 0.5.0 (2026-12-27)

### New

- A rule can say what a file finds by reflection

### Fixed

- A C# file that another project takes in counts for the tests of those projects alone
- A class behind an interface counts where something is seen to make it
- Fields, attributes and constraints of C# are no uses of a class
- A C# type within another is known by the outer one
- A call on a static class is no extension method
- Resources, comparisons of assemblies and making a known type are no reflection
- C# that only says the word database does not depend on SQL files
- Who asks a container for a type reaches what stands behind it

## 0.4.6 (2026-12-27)

### Fixed

- A word such as record in a string of C# declares nothing
- Pages, set-ups without a project and tests found by reflection count only for the C# tests that can use them
- C# tests with a base for browsers in another project are browser tests

## 0.4.5 (2026-12-26)

### Fixed

- WebApplicationFactory of any type of an app reaches the start of that app
- An extension method declares its own name, also with an attribute before this
- A delegate declares its own name and not what it gives back
- A private C# type is not taken for one of the same name elsewhere
- Code of an app does not depend on stand-ins among the tests
- A Startup of Xunit.DependencyInjection counts for all tests, and tests in a file class are known
- Tests reach an app by a factory of another project, and extension methods that are called unnamed

## 0.4.4 (2026-12-26)

### Fixed

- A base class of C# tests does not depend on the other base classes below it
- Reflection on the assembly of a C# type looks in the project of that type

## 0.4.3 (2026-12-26)

### Fixed

- A C# test marked [global::NUnit.Framework.Test] is found
- A C# call with this as its first argument declares no extension method
- Asking a C# assembly for its name or place is no reflection
- Words of a text such as "class fitted, " declare no C# class
- The name of a C# project loads nothing unless something is started or built
- A folder that a C# test lists is followed from the root or a temporary folder
- C# files are linked only where their projects can refer to each other

## 0.4.2 (2026-12-26)

### Fixed

- A webServer command of Playwright with a port put into it is read

## 0.4.1 (2026-12-26)

### Fixed

- Strings within the holes of a string of C# 11 and Python 3.12
- Include and exclude of Vitest decide which files are tests
- A .cfg of TLA+ finds the model that defines its names
- C# attributes in every form, and fewer tests that depend on everything
- Unit, integration and e2e for C# and Python
- A test that a tool did not run has not passed

## 0.4.0 (2026-12-26)

### New

- Bloodtest reads on Windows, and no outside programs for what the system knows

## 0.3.0 (2026-12-26)

### New

- A native version for Windows, with an install script and update

### Fixed

- javascript: Tests no longer pass on an old build when a package they use cannot be built
- Line ends that Git changes in a checkout make no difference

## 0.2.0 (2026-12-26)

### New

- Programs to download, an install script, and bloodtest update

### Fixed

- release: Leave a line between versions in the changelog

## 0.1.1 (2026-12-26)

### Fixed

- blood: Works with Blood 0.0.23, which refuses stores inside the checkout; they lie in `~/.cache/bloodtest/stores` now
- blood: Packages of the lock file that are missing are fetched

## 0.1.0 (2026-12-26)

The first release: runs only the tests a change can reach, for Blood, Rust, Go, C#, Python, TypeScript with Vue, Lean and TLA+.
