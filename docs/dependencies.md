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
macOS `.app` bundles. Set optional top-level `dunder = "2.6"` (or `"2.6.8"`) in
a package, dependency, or `[workspace]` `dunder.toml` to require that minimum
Dunder compiler version (enforced as `>= 2.6.0` / `>= 2.6.8` with no upper
bound across `build`, `run`, `check`, `test`, `build-tests`, `install`,
`update`, `add`, `pack`, and `publish`, as well as when resolving dependencies).
`import math` reads the root module; `import math.algebra`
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

## Registry dependencies

Packages published to a Dunder registry are declared under `[dependencies]`
using SemVer 2.0 version requirements. Both a string shorthand and an inline
table form are supported:

```toml
[dependencies]
json = "^1.2"
cli = "0.4"
exact = "=1.2.3"
bounded = ">=1.0, <2.0"
any = "*"
my_pkg = { version = "^1.2", registry = "company", package = "@org/pkg", capabilities = ["network"], native_libs = ["z"] }
```

### SemVer 2.0 requirements

Version requirements support Cargo-style comparators separated by commas:

- **`^` (caret, default):** `^1.2.3` allows `>=1.2.3, <2.0.0`; `^0.2.3` allows
  `>=0.2.3, <0.3.0`; `^0.0.3` allows `>=0.0.3, <0.0.4`. Bare versions without
  an operator (such as `"1.2"` or `"1.2.0"`) default to caret (`^`).
- **`~` (tilde):** `~1.2.3` allows `>=1.2.3, <1.3.0`; `~1.2` allows
  `>=1.2.0, <1.3.0`; `~1` allows `>=1.0.0, <2.0.0`.
- **`=`, `>`, `>=`, `<`, `<=`:** exact and range comparisons (partial versions
  such as `=1.2` match `>=1.2.0, <1.3.0`).
- **Wildcards:** `"*"`, `"1.*"`, and `"1.2.*"` match any non-prerelease version
  in that range.
- **Pre-releases and build metadata:** Pre-release tags require a full
  `MAJOR.MINOR.PATCH` in a comparator, and a pre-release version only matches
  when at least one comparator names a pre-release with the same
  `MAJOR.MINOR.PATCH`. Build metadata (`+...`) is disallowed in requirements.

### String shorthand vs. local paths

A string value in `[dependencies]` is parsed as a registry version requirement
when it is `"*"`, or when it begins with an ASCII digit, `^`, `~`, `=`, `<`, or
`>`, contains at least one digit, and contains no `/` or `\`:

- `"../tools"`, `"./lib"`, and `"bibliotek"` remain local `path` dependencies.
- `"^1.2"`, `"1.2.0"`, `">=1.0, <2.0"`, and `"*"` are registry version
  requirements.

### Inline tables and scoped or hyphenated packages

Because the dependency key in `[dependencies]` is the Dunder import identifier
(ASCII letters, digits, and `_`, not starting with a digit and not `std` or
`sys`), scoped (`@org/pkg`) or hyphenated (`my-pkg`) registry packages use the
`package` field alongside an identifier key:

```toml
[dependencies]
pkg = { version = "^0.4", package = "@org/pkg" }
```

Inline registry dependency fields:

- `version`: required SemVer requirement string. Cannot be combined with `path`
  or `git`.
- `registry`: optional configured registry name (defaults to `"default"`).
- `package`: optional registry package name (`[a-z][a-z0-9_-]*` up to 64
  characters, not ending in `-` or `_` and not `std`/`sys`; or scoped
  `@org/pkg` up to 128 bytes).
- `capabilities` and `native_libs`: enforced identically to `path` and `git`
  dependencies.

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

## Registries and custom stores

Registry endpoints can be configured in `dunder.toml`, globally in
`$DUNDER_HOME/config.toml`, or via environment variables.

### Configuring `[registries]`

A manifest or `$DUNDER_HOME/config.toml` declares named registries under
`[registries]` using either a URL string or `{ index = "..." }`:

```toml
[registries]
default = "https://registry.example.test"
company = { index = "https://packages.company.test/dunder" }
local_store = "file:///opt/dunder-store"
```

- Supported schemes are `https://`, `http://`, and `file://` (with an absolute
  path for `file://`).
- Registry names must be 1–64 characters, start with an ASCII letter, and
  contain only ASCII letters, digits, `-`, and `_`.
- `"default"` is used whenever a dependency omits `registry`.

### Global configuration, credentials, and environment overrides

- **Home directory (`$DUNDER_HOME`):** Defaults to `~/.dunder` (or
  `%USERPROFILE%/.dunder` on Windows when `HOME` is unset, or `build/.dunder`
  when neither is set).
- **`$DUNDER_HOME/config.toml`:** Global `[registries]` table used across
  projects.
- **`$DUNDER_HOME/credentials.toml`:** Stores per-registry authentication tokens
  with private file permissions (`0600` on POSIX), written by `dunder login`:
  ```toml
  [registries.default]
  token = "your-token"
  ```
- **Environment variables:**
  - `DUNDER_REGISTRY_DEFAULT` overrides the `"default"` registry URL.
  - `DUNDER_REGISTRIES_<UPPER_UNDERSCORE>_INDEX` overrides any registry URL
    (uppercase the registry name and replace `-` with `_`, e.g. `corp-eu` ->
    `DUNDER_REGISTRIES_CORP_EU_INDEX`).
  - `DUNDER_TOKEN` sets the token for `"default"`.
  - `DUNDER_REGISTRIES_<UPPER_UNDERSCORE>_TOKEN` sets the token for a named
    registry.

URL resolution precedence is: environment variable > package `dunder.toml`
`[registries]` > enclosing workspace `dunder.toml` `[registries]` >
`$DUNDER_HOME/config.toml`. Token resolution precedence is: `--token` CLI flag
(for `publish` / `yank`) > environment variable > `$DUNDER_HOME/credentials.toml`.

### Package and store CLI commands

- **`dunder add <pkg>[@<req>] [--registry <name>] [--as <alias>] [--cap <cap>]... [--native-lib <lib>]... [--offline] [--locked]`:**
  Adds or updates a registry dependency in `dunder.toml` and updates
  `dunder.lock` (rolling back `dunder.toml` if resolution fails). If `@<req>`
  is omitted, Dunder queries the registry for the latest compatible non-yanked
  version and writes `^<version>`. For `@org/pkg`, the default import key is
  `pkg` unless `--as <alias>` is given. Cannot be run directly on a virtual
  workspace manifest; run inside a member package instead.
- **`dunder pack [-o <path>]`:**
  Validates that the current package has `name` (valid registry package name),
  a SemVer `version`, `root`, and no `path` or `git` dependencies, then writes a
  reproducible `.tar.gz` archive to `build/package/<pkg_key>-<version>.tar.gz`
  (or `-o <path>`) and prints its size and SHA-256 digest. Symlinks and
  `build/`, `target/`, `.git/`, `.dunder/`, `.DS_Store`, and `dunder.lock` are
  excluded.
- **`dunder publish [--registry <name>] [--token <tok>] [--dry-run]`:**
  Validates and packs the current package and publishes it to a `file://` or
  HTTP(S) store/registry. `--dry-run` prints the target URL, archive size,
  SHA-256 digest, and index metadata JSON without uploading.
- **`dunder yank <pkg>@<version> [--undo] [--registry <name>] [--token <tok>]`:**
  Marks a published package version as yanked (or restores it with `--undo`).
- **`dunder login [--registry <name>] [--token <tok>]`:**
  Saves a registry token to `$DUNDER_HOME/credentials.toml` (reads `--token`,
  else `DUNDER_TOKEN`, else prompts on stdin).
- **`dunder search [query] [--registry <name>]`:**
  Searches a `file://` or HTTP(S) store and prints `<name> = "<latest>" (<n> versions)`
  for packages with at least one non-yanked version.
- **`dunder store init <dir> [--public-url <url>]`** (alias `dunder registry init`):
  Initializes a static package store directory with `index/`, `packages/`,
  `.lock`, and `config.json`.
- **`dunder store serve --dir <dir> [--addr <host:port>] [--token <tok>] [--public-url <url>] [--read-only]`** (alias `dunder registry serve`):
  Runs a built-in HTTP/1.1 package store server (default `127.0.0.1:8080`),
  auto-initializing `--dir` if `config.json` is absent (unless `--read-only`).
  When `--token` is set, write endpoints require `Authorization: Bearer <tok>`.

### Sparse-index and HTTP store protocol

A Dunder package store (local `file://` directory or HTTP(S) server) uses a
sparse NDJSON index and verified `.tar.gz` archives (`curl` is used for HTTP(S)
requests, and `gzip` for compression/decompression):

- **`config.json`:** JSON object with `"dl"` (tarball URL template, defaulting
  to `<registry>/packages/{name}/{version}.tar.gz`) and optional `"api"` (base
  API URL for publishing, yanking, and searching).
- **`index/<sparse>.ndjson`:** Newline-delimited JSON records, one per published
  version, with `name`, `vers`, `deps` (`name`, `package`, `req`, `registry`,
  `capabilities`, `native_libs`), `cksum` (64-char lowercase hex SHA-256),
  `yanked` (boolean), and optional `dunder` (minimum compiler requirement).
  The sparse path for `<name>` is:
  - 1 character: `1/<name>.ndjson`
  - 2 characters: `2/<name>.ndjson`
  - 3 characters: `3/<first-char>/<name>.ndjson`
  - 4+ characters: `<c0c1>/<c2c3>/<name>.ndjson`
  - Scoped `@org/pkg`: `@org/pkg.ndjson`
  HTTP index fetches support `ETag` and `If-None-Match` (`304 Not Modified`).
- **`packages/<name>/<version>.tar.gz`:** Source archive fetched and verified
  against `cksum`.
- **HTTP store API routes (`dunder store serve`):**
  - `GET /health` -> `200 {"ok":true}`
  - `GET /config.json` -> `200` endpoint config
  - `GET /index/<sparse>.ndjson` -> `200` NDJSON or `304 Not Modified`
  - `GET /packages/<name>/<version>.tar.gz` -> `200` gzip archive or `304`
  - `PUT /api/v1/packages/<name>/<version>` -> `201 {"ok":true}` (Bearer auth;
    request body `[4-byte big-endian metadata length][metadata JSON][.tar.gz]`)
  - `POST /api/v1/packages/<name>/<version>/yank` and `/unyank` -> `200 {"ok":true}`
  - `GET /api/v1/search?q=<query>` -> `200 {"packages":[...]}`

## Lockfile and updates

The first successful resolution of the entire dependency graph writes
`dunder.lock` in the root project (or workspace root). Check the file in
alongside `dunder.toml`. A dependency's own `dunder.lock` is not used by the
consuming project.

- **`version = 1`:** Written when the graph contains only Git dependencies (or
  no external dependencies), recording each `[[git]]` URL, selector, and full
  commit identifier.
- **`version = 2`:** Written whenever registry dependencies are present,
  recording both `[[git]]` entries and sorted `[[package]]` entries (`name`,
  `version`, `registry`, and SHA-256 `checksum`).

Normal builds preserve locked commits and locked package versions even if a
branch, tag, or registry index advances:

```sh
dunder build
dunder check --locked
dunder test --offline --locked
dunder update
```

- **Yanked versions:** Index resolution skips `yanked: true` versions, except
  when a compatible version is already pinned in `dunder.lock`—existing locked
  builds keep working until `dunder update` selects a newer non-yanked release.
- **Unification and parallel major versions:** Requirements within the same
  SemVer compatibility group (`M` for `M >= 1`, `0.m` for `0.m`, or `0.0.p` for
  `0.0.p`) are unified to a single version satisfying every dependent;
  conflicting bounds within the same compatibility group fail resolution.
  Incompatible major groups (such as `^1.2` and `^2.0`) resolve independently
  and coexist in `dunder.lock` and the compiled program.

`dunder update` refreshes Git refs and sparse registry indexes and updates
`dunder.lock` without compiling the program. A pinned `rev` continues to point
to the same commit. Changed or removed requirements are reflected in the lockfile
on the next resolution. Manifest errors, missing sources, dependency cycles, or
unification conflicts leave the previous lockfile untouched. Program output is
published only after a successful build.

`--locked` rejects any resolution that needs to add, upgrade, or otherwise
modify `dunder.lock` (including a missing lockfile when external dependencies
are declared). It does not forbid network access; a locked commit or tarball may
need to be fetched if it is not already in the local cache.

`--offline` forbids fetching and requires sources, cached indexes, and tarballs
to be present locally. The flag can be combined with `--locked` and used with
`build`, `run`, `check`, `test`, `build-tests`, `install`, `update`, and `add`.

## Cache and transitive dependencies

External sources are stored in a shared cache under `$DUNDER_HOME` (or
`~/.dunder` when `DUNDER_HOME` is unset, or `%USERPROFILE%/.dunder` on Windows
when `HOME` is unset; otherwise `<project>/build/.dunder`):

- **Git cache (`$DUNDER_HOME/git`):** Each checkout is at a fixed, detached
  commit. Sources must not be edited there; use `path` for a library you are
  developing locally. A modified cache checkout is rejected.
- **Registry cache (`$DUNDER_HOME/registry`):** Stores cached `config.json`
  and sparse indexes with `.etag` files under `index/<sha256(url)>/`, verified
  `.tar.gz` archives under `cache/<sha256(url)>/<pkg_key>/<version>.tar.gz`,
  and extracted read-only source trees under
  `src/<sha256(url)>/<pkg_key>/<version>/` (with `.dunder-registry-stamp`,
  where scoped `@org/pkg` uses `@org__pkg`). Tarball SHA-256 checksums and
  cache stamps are verified before use, and symlinks along cache paths are
  rejected.

The cache can be deleted and recreated from the manifest and lockfile.
Concurrent resolutions in the same project are coordinated before the cache and
lockfile are published.

A library can have its own `[dependencies]`, including mixtures of registry
packages, Git sources, and local subdirectories (published registry packages
may only depend on registry packages). Local dependencies and the manifest's
`root` inside a Git or registry package must stay within that package's
checkout or extracted directory, even through symbolic links. All imports go
through Dunder's regular module and capability checks. Resolution executes no
build scripts, Git hooks, or submodule builds.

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

### Shared registries, lockfile, and build cache

A virtual or hybrid workspace root `dunder.toml` can also declare `[registries]`,
which all workspace members inherit automatically (a member's own
`[registries]` can add or override entries unless overridden by environment
variables).

When working inside any member of a workspace:

- `dunder.lock` (`version = 1` or `version = 2` when registry packages are used)
  is stored at the workspace root (`<workspace>/dunder.lock`).
- Checking, building, testing, or updating a single member preserves `[[git]]`
  and `[[package]]` lockfile entries belonging to other workspace members rather
  than pruning them.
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
- **`dunder clean [--all] [--workspace]`:** Removes build artifacts under `build/`. Without
  flags, the cache in `build/.dunder` is preserved; `--all` removes all of
  `build/`, and `--workspace` cleans across workspace members.
- **`dunder install`:** Builds the project's binary (or a selected `--bin <name>`,
  `--example <name>`, or positional `.ddr` file) for the host platform and installs it atomically as
  `<name>` in the target directory. Without `--dir` or `--prefix`, the same
  directory as the `dunder` binary is used (when launched via `PATH` or path);
  with `--dir=DIR` (or `--dir DIR`) or `--prefix=PREFIX` (or `--prefix PREFIX`),
  it is installed into `DIR` or `PREFIX/bin`.
- **`dunder skill` (alias `dunder --skill`):** Prints the bundled AI-agent
  language guide (`--list`, `--all`, `<topic>`, `--write [dir]`, and
  `--check [dir]` to verify a project's `.agents/skills/dunder/` matches the
  installed compiler).
- `dunder test` runs every test in the imported source tree once per canonical
  file. Tests in imported third-party packages are included and reported with
  their path. The standard library's own tests run when the library is tested
  directly.
- The `packages/zlib` package provides capability-free zlib compression,
  decompression, and checksums (`compress`, `compress_stored`, `decompress(input, max_bytes) -> Result<[]u8, string>`, `adler32`/`adler32_update`, and `crc32`/`crc32_update`). For `decompress`, the limit applies to
  the number of uncompressed bytes (an empty result fits at limit zero), and the
  decoder checks Adler-32 and rejects preset dictionaries.
  [Package and tests](../packages/zlib)

[`Manifest parser`](../selfhost/driver/manifest.ddr) · [`CLI`](../selfhost/driver/cli.ddr)
