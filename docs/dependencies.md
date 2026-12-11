# Dependencies in `dunder.toml`

A project declares importable source libraries under `[dependencies]`:

```toml
name = "app"
version = "0.1.0"
root = "src/main.ddr"
test_root = "tests/suite.ddr"

[dependencies]
math = { git = "https://github.com/your-team/dunder-math.git" }
tools = { path = "../tools" }
```

Replace the example URL with a real repository. The source can be hosted on
GitHub or another Git server; HTTPS and SSH use the installed Git client's
standard authentication. Git must be in `PATH` when the project has Git
dependencies. Projects with only local dependencies do not require Git.

The import name is the key in the manifest, for example `import math`. It must
be a Dunder identifier and must not be `std` or `sys`. The library's
`dunder.toml` specifies its `root`, which can be a library module without `main`:

```toml
root = "src/lib.ddr"
```

Library manifests do not need a `name`. To build a native C-ABI archive or
shared library directly with `dunder build`, set top-level `kind` in
`dunder.toml` (`"bin"` by default, or `"staticlib"` / `"dylib"`):

```toml
name = "mathlib"
kind = "staticlib"
root = "src/lib.ddr"
test_root = "tests/suite.ddr"
```

When `kind` is `"staticlib"` or `"dylib"`, `dunder build` emits
`build/<target>/lib<name>.a` (or `<name>.lib` on Windows) or
`build/<target>/lib<name>.dylib` / `.so` / `<name>.dll` by default, while
`--kind <bin|staticlib|dylib>`, `--staticlib`, and `--dylib` override the
manifest setting per build. `dunder test` and `--example` always compile
executables regardless of `kind`. The optional top-level `version` field
(also created by `dunder init`) is used, among other places, in `Info.plist` for
macOS `.app` bundles. `import math` reads the root module; `import math.algebra`
reads `algebra.ddr` in the root module's directory. If a manifest is absent, the
directory's modules can be used via explicit submodule imports.

## Capabilities

A package that declares a capability in an imported module must have it granted
in the importing package's manifest. Specify it under `capabilities` on the
dependency. The example grants the library permission to use the filesystem.

```toml
[dependencies]
imageloader = { path = "../imageloader", capabilities = ["filesystem"] }
```

Allowed names are `filesystem`, `network`, `process`, `stdio`, and `unsafe`. An
omitted list yields an empty set. For a transitive import, the capability must
be granted along the entire dependency chain.

Dependencies that link native libraries via `@link(...)` also require an
explicit allowlist in `native_libs` (default `[]`, or `["*"]` for unrestricted
linking):

```toml
[dependencies]
sqlite = { path = "../dunder/packages/sqlite", capabilities = ["filesystem", "unsafe"], native_libs = ["/usr/lib/libsqlite3.dylib", "libsqlite3.so.0"] }
```

Projects that link local native shared libraries can also list search
directories under `[native]` (resolved relative to `dunder.toml`) so `dunder build`,
`dunder run`, `dunder check`, and `dunder test` verify exports at compile time
and stage libraries automatically without manual `--rpath` flags:

```toml
[native]
lib_dirs = ["libs"]
stage = true
```

See [FFI and manifest policy](ffi.md) for the full `[native]`, `[native.libs.*]`,
`[target.<target>.native]`, and `[app]` sections as well as `-L` / `--lib-dir`,
`--link`, and `--no-stage`.

## Selecting a Git version

A Git source may have at most one of `branch`, `tag`, and `rev`:

```toml
[dependencies]
branch = { git = "https://github.com/your-team/library.git", branch = "main" }
release = { git = "https://github.com/your-team/other.git", tag = "v1.2.0" }
exact = { git = "https://github.com/your-team/third.git", rev = "0123456789abcdef0123456789abcdef01234567" }
subpkg = { git = "https://github.com/your-team/monorepo.git", branch = "main", subdir = "packages/http" }
```

For monorepos, `subdir` can specify a relative subdirectory within the Git
checkout where the dependency's `dunder.toml` and source code reside (without
`..` or a leading `/`). The lockfile stores the resolved commit and directory
for the same Git source. Without a selector, the repository's default branch is
used. `rev` can be any Git revision, though a full commit identifier fixes the
source already in the manifest. `path` and `git` cannot be combined. Local paths
are relative to the manifest's directory; the short form `tools = "../tools"`
also works. Inline tables are written on one line. Values can be standard
double-quoted TOML strings or single-quoted literal strings. Comments outside
strings begin with `#`.

## Lockfile and updates

The first successful resolution of the entire dependency graph writes
`dunder.lock` in the root project. The lockfile contains the Git URL, selector,
and full commit identifier for every direct and transitive Git source. Check the
file in alongside `dunder.toml`. A library's own lockfiles are not used by the
consuming project.

Normal builds preserve locked commits even if the branch or tag moves:

```sh
dunder build
dunder check --locked
dunder test --offline --locked
dunder update
```

`dunder update` resolves sources again and updates the lockfile without
compiling the program. A pinned `rev` continues to point to the same commit.
Changed or removed requirements are reflected in the lockfile on the next
resolution. Manifest errors, missing sources, dependency cycles, or name
conflicts leave the previous lockfile untouched. Program output is published
only after a successful build.

`--locked` rejects a resolution that needs to modify the lockfile. A missing
lockfile with Git dependencies is also an error. The flag does not forbid
network access; a locked commit may need to be fetched if it is not already
present locally.

`--offline` forbids fetching and requires the source to be in the local cache.
The flag can be combined with `--locked` and used with `build`, `run`, `check`,
`test`, `build-tests`, `install`, and `update`.

## Cache and transitive dependencies

Git sources are stored in a shared cache under `$DUNDER_HOME/git` (or
`~/.dunder/git` when `DUNDER_HOME` is unset, or `%USERPROFILE%/.dunder/git` on
Windows when `HOME` is unset); when none of those environment variables are set,
the root project's `build/.dunder/git` is used. Each checkout is at a fixed,
detached commit. Sources must not be edited there; use `path` for a library you
are developing locally. A modified cache checkout is rejected. The cache can be
deleted and recreated from the manifest and lockfile. Concurrent resolutions in
the same project are coordinated before the cache and lockfile are published.

A library can have its own `[dependencies]`, including mixtures of Git sources
and local subdirectories. Local dependencies and the manifest's `root` inside a
Git checkout must stay within the same checkout, even through symbolic links.
All imports go through Dunder's regular module and capability checks.
Resolution executes no build scripts, Git hooks, or submodule builds.

Each package has its own isolated dependency namespace and sees only the names
declared in its own `[dependencies]`. Two different packages can bind the same
import name to different sources or versions in the same build without
colliding, and transitive dependencies do not leak into the root package's
namespace. However, duplicate keys within the same `dunder.toml` and cycles
between packages cause errors before compilation begins.

## Workspaces

A multi-package repository can group related packages under a `[workspace]`
section in a root `dunder.toml`. A workspace shares a single `dunder.lock`,
a single `build/` output directory, and a shared incremental SSA fragment cache
at `<workspace>/build/.dunder-ssa-cache/<target>`.

### Virtual and hybrid workspaces

A **virtual workspace** has only a `[workspace]` table and no top-level package
`name` or `root`:

```toml
[workspace]
members = ["crates/*", "ws_app"]
exclude = ["crates/experimental"]
```

A **hybrid workspace** declares both a root package (`name` and `root`) and a
`[workspace]` table. The root package is automatically included as a workspace
member alongside the listed `members` (listing `"."` in `members` is also
accepted and deduplicated):

```toml
name = "ws_app"
version = "0.1.0"
root = "src/main.ddr"

[dependencies]
pkg_a = { path = "crates/pkg_a" }

[workspace]
members = ["crates/*"]
```

Member and `exclude` patterns must be relative paths inside the workspace root
(absolute paths, backslashes, and `..` segments are rejected). `*` matches zero
or more characters within a single path segment (for example `crates/*` or
`packages/pkg_*`). Expanded member directories are sorted deterministically,
deduplicated, filtered by `exclude`, verified to stay inside the workspace root,
and required to contain a valid package `dunder.toml` with a unique `name`.

Packages inside a workspace depend on each other using normal relative `path`
dependencies in their own `dunder.toml`, for example
`pkg_a = { path = "../pkg_a" }`.

### Shared lockfile and build cache

When working inside any member of a workspace:

- `dunder.lock` is stored at the workspace root (`<workspace>/dunder.lock`).
- Checking, building, testing, or updating a single member preserves lockfile
  entries belonging to other workspace members rather than pruning them.
- `dunder update --workspace` (or `dunder update` at a virtual workspace root)
  resolves all workspace members together against one shared store and prunes
  stale pins cleanly.
- Default build outputs go under `<workspace>/build/<target>/...` (and test
  suites under `<workspace>/build/<target>/tests/<member>/suite`).
- With `--incremental`, compiled SSA fragments are cached in
  `<workspace>/build/.dunder-ssa-cache/<target>` so members reuse shared codegen.

### Workspace commands

- `--workspace` runs across all expanded workspace members in deterministic
  order for `check`, `test`, `build`, `update`, `fmt`, and `clean`. In
  `dunder build --workspace`, source-only library members (without `kind` or
  `fn main()`) are type-checked and borrow-checked while binary and
  `staticlib`/`dylib` members emit their artifacts.
- `-p <name>` / `--package <name>` targets a single workspace member by its
  `name` from anywhere in the workspace (`build`, `run`, `check`, `test`,
  `build-tests`, `install`, `update`, and `fmt`).
- Running `dunder check`, `dunder test`, `dunder build`, `dunder update`,
  `dunder fmt`, or `dunder clean` directly from a virtual workspace root
  operates on the whole workspace automatically. Use `-p <name>` with
  `dunder run` or `dunder install` in a virtual workspace.

```sh
dunder check --workspace
dunder test --workspace
dunder build --workspace --incremental
dunder run -p ws_app
dunder fmt --workspace --check
dunder update --workspace
dunder clean
```

## Named binaries (`[bins]`)

A package that provides multiple CLI tools or executables—or a binary-suite
package without a primary library/program `root`—declares named entry points
under `[bins]` in `dunder.toml`:

```toml
name = "repo-tools"
version = "0.1.0"
default_bin = "check"
test_root = "tests/suite.ddr"

[bins]
check = "src/check.ddr"
fmt-all = "src/fmt_all.ddr"
```

- **Optional `root`:** When `[bins]` contains at least one entry, top-level
  `root` may be omitted (`dunder build` and `dunder check` operate on all
  declared `[bins]`, and a library `root` alongside `[bins]` is type- and
  borrow-checked during `dunder build` while each `[bins]` entry produces an
  executable). Note that packages imported as `[dependencies]` must still
  declare `root`.
- **Listing and selecting:** Run `dunder --list-bins` to print sorted binary
  names from the nearest manifest (or across all members of a virtual
  workspace). Pass `--bin <name>` (or `--bin=<name>`) to `dunder build`,
  `dunder run`, `dunder check`, or `dunder install`.
- **Running and installing:** Set `default_bin = "<name>"` to pick the binary
  for bare `dunder run` or `dunder install` (when `default_bin` is omitted and
  there is a single `[bins]` entry without `root`, that entry is chosen
  automatically; otherwise `--bin <name>` is required).
- **Output paths:** Without `-o`, each binary is written to
  `build/<target>/<name>` (or `<workspace>/build/<target>/<name>` inside a
  workspace, with `.wasm`/`.exe`/`.app` applied as usual), never under
  `examples/`.
- **Workspace `--bin` resolution:** From a virtual workspace root, `dunder run
  --bin <name>` (as well as `build`, `check`, and `install`) automatically
  resolves the member declaring `<name>` when unique, or prompts for
  `-p <package>` if multiple members declare the same binary name.

## Runnable examples

Run `dunder --list-examples` to display one name per line. The command starts
from the nearest `dunder.toml` and can be run offline. `dunder run --example`
without a name also lists the available examples.

A standalone project under `examples/<name>/dunder.toml` can be run directly
from the main project with `dunder run --example <name>`. The directory name is
the name on the command line. Dunder uses the example project's `root`,
dependencies, capabilities, and lockfile. Arguments after `--` are passed to the
program.

For examples that share the main project's manifest, specify the root files
under `[examples]`. An explicit entry takes precedence if an example project
directory has the same name.

```toml
name = "app"
root = "src/main.ddr"
test_root = "tests/suite.ddr"

[dependencies]
tools = { path = "../tools" }

[examples]
atlas = "examples/atlas.ddr"
```

Select an example with `--example <name>` or `--example=<name>` during `build`,
`run`, `check`, and `install`.

```sh
dunder run --example atlas -- arg1
dunder build --example atlas
dunder check --example atlas
```

A path in `[examples]` is resolved relative to the manifest's directory and uses
that project's dependency graph and `dunder.lock` (including `--offline` and
`--locked`). Without `-o`, output is written to
`build/<target>/examples/<name>` (with `.wasm` for `wasm32`/`wasm32-wasi`,
`.exe` for `x86_64-windows`, and `.app` with `--app`), so examples with the same
filename do not collide with each other or with the main program. `root` and
`test_root` remain the defaults when `--example` is omitted.

Example names consist of ASCII letters, digits, `_`, and `-` without a leading
`-`. `--example` cannot be combined with a positional `.ddr` file.

Library projects (or projects whose primary demo is an example) can also set
top-level `default_example = "<name>"` in `dunder.toml` (validated with the same
example-name rules). When `dunder run` is invoked without `--example` or a
positional `.ddr` file, Dunder automatically selects `default_example`.

### Tab completion in zsh

Add this line to `~/.zshrc`, or run it directly in zsh to enable completion in
the current shell:

```zsh
eval "$(dunder shim zsh)"
```

Press Tab after `dunder ` to see commands. After `dunder run --example `, Tab
suggests examples from the project in the current directory. Type the beginning
of a name and press Tab to complete it. The same completion is available for
`build`, `check`, and `install`. If `$SHELL` points to zsh, you can omit `zsh`
from `dunder shim zsh`.

## Running, installing, and testing

- **Binary name in `build/` from `dunder.toml`:** Without `-o`, the project's
  built binary under `build/<target>/<name>` is named after the package's `name`
  in `dunder.toml` (with `.wasm` for `wasm32`/`wasm32-wasi`, `.exe` for
  `x86_64-windows`, and `.app` with `--app`) instead of the source file's stem
  (`main`).
- **Working directory during `dunder run`:** When `dunder run` launches the
  built binary, the program always runs in the caller's current working
  directory (even when running `dunder.toml`, `--example`, or a file in another
  directory), so relative file paths and arguments are interpreted the same way
  as when the binary is run directly.
- **`dunder init [name] [--lib]`:** Creates a new project (or a library with
  `--lib`) with `dunder.toml`, `src/main.ddr` (or `src/lib.ddr`), and
  `tests/suite.ddr`.
- **`dunder clean [--all]`:** Removes build artifacts under `build/`. Without
  flags, the cache in `build/.dunder` is preserved; `--all` removes all of
  `build/`.
- **`dunder install`:** Builds the project's binary (or a selected `--example`
  or positional `.ddr` file) for the host platform and installs it atomically as
  `<name>` in the target directory. Without `--dir` or `--prefix`, the same
  directory as the `dunder` binary is used (when launched via `PATH` or path);
  with `--dir=DIR` (or `--dir DIR`) or `--prefix=PREFIX` (or `--prefix PREFIX`),
  it is installed into `DIR` or `PREFIX/bin`.
- `dunder test` runs every test in the imported source tree once per canonical
  file. Tests in imported third-party packages are included and reported with
  their path. The standard library's own tests run when the library is tested
  directly.
- The `packages/zlib` package decodes a zlib stream with
  `decompress(input, max_bytes) -> Result<[]u8, string>`. The limit applies to
  the number of uncompressed bytes. An empty result fits at a limit of zero. The
  decoder checks Adler-32 and rejects preset dictionaries.
  [Package and tests](../packages/zlib)

[`Manifest parser`](../selfhost/driver/manifest.ddr) · [`CLI`](../selfhost/driver/cli.ddr)
