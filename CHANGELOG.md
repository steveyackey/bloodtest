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
