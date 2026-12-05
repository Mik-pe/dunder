# Developing Dunder

Work on `main` and push verified changes to `origin/main`.
Coordinate parallel work in separate files or working directories.

Allowed languages in the repo are Dunder (`.ddr`) for the compiler, libraries,
tools, and tests; thin POSIX `sh` solely for bootstrap, installation, and
launcher scripts that must run before the compiler is built; and C/assembly
(`.c`/`.S`) solely for standalone FFI/ABI test fixtures and benchmark
references. Do not add code, scripts, or tests in Python,
JavaScript/TypeScript, Rust, Go, or other languages — if something is missing
to write it in Dunder, extend the standard library or a Dunder package instead.

Build the compiler from the frozen seed with `tools/bootstrap.sh`. Verify
changed behavior using the self-built compiler, expected outputs, and
diagnostics. Run `tools/verify-selfhost.sh` for the full test suite.

Builds and tests run locally or on an explicitly chosen machine, without
Cargo or GitHub CI. On macOS, `tools/verify-selfhost.sh --linux arm64`
or `--linux x86_64` cross-builds the compiler and test tools. The Linux tests
run with those binaries in Kiri. Run release packaging and its tests on macOS.
Run benchmarks only on request.

`../dunder-hundmat` is Dunder's testbed of real programs, including
Tabell, an HTTP server, and graphics examples. Use those programs to discover
and test improvements in Dunder. Changes in Hundmat should serve that purpose.
Place general improvements to the language, compiler, and standard library
here.

Use synthetic or public test fixtures. Omit names and contents
from private projects in Dunder's code, documentation, and commit messages.
