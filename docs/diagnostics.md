# Guidelines for Compiler Diagnostics and the Help System

Dunder's compiler and toolchain must never leave a user or an agent with only a
bare error code or a cryptic internal message. Every error and warning must
explain **what** went wrong, **where** in the source code it occurred (along
with any related cause via `note:`), and **how** to fix the problem (`help:` and
`dunder explain`).

## Message guidelines

1. **Understandable primary message without requiring a lookup**:
   - Write concise, accurate prose using the user's own names and types (e.g., `type mismatch: expected string, got i32`), never just a code (`E3001`) or internal symbol names like `__dunder_module_*`.
   - Preserve exact source spans (`path:line:col`) so snippets and underlines (`^^^`) point to the offending expression or token.
2. **Secondary spans (`note:`) when the cause is on another line**:
   - For moved values (`E4001`): point to the line where the value was moved (`note: value 'x' moved here`).
   - For borrow conflicts (`E4003`) or lifetime errors: point to the line where the active borrow started (`note: mutable borrow of 'x' started here` or `note: borrow of 'x' started here`).
   - For mutating an immutable binding (`E4002`): point to the binding's or parameter's declaration.
   - For generic errors: show the call site and the specialized signature.
3. **Concrete fix suggestions (`help:`) and "did you mean?"**:
   - Catch common language-transfer mistakes directly at the source (e.g., `let`/`var` → `:=`, `func`/`def` → `fn`, `int`/`String`/`Vec` → `i32`/`string`/`[]T`, `.len()` → `.len`, missing parentheses on method calls).
   - Provide type-specific suggestions on type errors (`.str()`, `.as_str()`, `&...`, `&mut ...`, `.clone()`, `.Some(...)`/`.Ok(...)`, explicit conversion `i64(x)`).
   - Use edit distance (`diag.closest_match`) for misspelled commands, locals, types, methods, fields, variants, and capabilities (`did you mean '...'?`).
4. **Consistent error codes and no spurious cascading errors**:
   - Classify every diagnostic consistently (`E1xxx` syntax/lexer/encoding, `E2xxx` modules/names/visibility, `E3xxx` types/traits/generics/patterns, `E4xxx` ownership/borrows/resources/regions, `E5xxx` `unsafe`/capabilities/FFI/tasks, `E9xxx` internal IR verification, `W1xxx` warnings).
   - Never emit a generic unclassified error code (such as `E1000`), and minimize follow-on errors after parsing or type lowering (for example, recover `let x = 1` as a local binding after reporting `E1002`).
5. **Machine-readable parity (`--agent` and `dunder lsp`)**:
   - `dunder check --agent` and `dunder build --agent` emit NDJSON records with `code`, `path`, `start`, `end`, `message`, plus optional 1-based `line`, `col`, `note_path`, `note_start`, `note_end`, `note_line`, `note_col`, `note`, and `help`.
   - `dunder check --agent` excludes `<stdlib/*>` binding records by default to keep output concise; pass `--include-stdlib` to include standard-library bindings, or `--diagnostics-only` to omit all `"kind":"binding"` records and emit only diagnostics and the final status record.
   - `dunder lsp` shares the same analysis pipeline as `dunder check`, includes `note:` and `help:` in diagnostic text, emits LSP `relatedInformation` with a clickable source location for secondary `note:` spans, and uses exact `immutable_binding_note` to offer an automatic `mut` code action only on local bindings where `mut` is valid.

## Built-in compiler help

The compiler provides built-in help at three levels:

- **Overview and command-specific help**:
  - `dunder --help` and `dunder help` group commands by task (`build`, `run`, `check`, `test`, `init`, `fmt`, `explain`, etc.).
  - `dunder <command> --help` and `dunder help <command>` show exact usage and valid flags for the command. (`dunder run prog.ddr -- --help` forwards `--help` to the user program.)
  - On a misspelled command (e.g., `dunder bild`), the closest command is suggested with `did you mean 'build'?`.
- **Built-in agent skill and language references (`dunder skill` / `dunder --skill`)**:
  - `dunder skill` (alias `dunder --skill`) prints the bundled `SKILL.md` with core Dunder guidelines, idioms, and a reference index.
  - `dunder skill <topic>` prints one or more references (`syntax`, `ownership`, `stdlib`, `concurrency-ffi`, `packages-tooling`), `dunder skill --list` lists topics and aliases, `dunder skill --all` prints the complete bundle, `dunder skill --write [dir]` syncs `SKILL.md` and `references/` to disk (default `.agents/skills/dunder`), and `dunder skill --check [dir]` verifies a materialized skill directory matches the installed compiler.
- **In-depth error code explanation (`dunder explain`)**:
  - `dunder explain <CODE>` (e.g., `dunder explain E4003` or case-insensitive `dunder explain e4003`) displays an explanation, broken vs. fixed code examples, and resolution advice.
  - `dunder explain --list` lists all diagnostic codes with a short summary.
  - When printing human-readable errors to `stderr`, the compiler caps output at 50 errors (`... (+N more errors omitted)`) and ends with `For more information about this error, try 'dunder explain <CODE>'.` (or `For more information about these errors, try 'dunder explain <CODE>' (+K other codes).` when multiple error codes occur).

## Diagnostic codes

| Code | Area | Meaning |
| --- | --- | --- |
| `E1001` | Lexer & literals | Unterminated string/comment, invalid escape sequence, malformed f-string, or invalid UTF-8. |
| `E1002` | Syntax | Unexpected or missing token, such as `let`/`var`, `func`/`def`, or missing `}`/`else`. |
| `E1003` | Limits | Expression or type parsing exceeds maximum nesting depth (128). |
| `E1004` | Declaration placement | Misplaced `capability` declaration, invalid attributes, or `pub impl`. |
| `E1005` | Control flow | `break`/`continue` outside a loop or jump (`return`/`?`/`break`/`continue`) inside `defer`. |
| `E1099` | Embedded text & encoding | Embedded text asset (e.g. `@embed_file(...)`) is not valid UTF-8. |
| `E2001` | Modules & imports | Missing module, file extension in `import`, import cycle, or invalid import path. |
| `E2002` | Unknown name | Unknown local variable, function, constant, or borrow source. |
| `E2003` | Unknown type or member | Unknown type, method, struct field, enum variant, or trait. |
| `E2004` | Visibility | Access to a private declaration from another module without `pub`. |
| `E2005` | Duplicate | Duplicate declaration, local variable, field, variant, method, or import alias. |
| `E2006` | Structure & opaque boundaries | Missing `main`, access to fields/constructor of an external `opaque struct`, or reserved `__` name. |
| `E3001` | Type errors | Type mismatch, invalid operator, or disallowed closure conversion. |
| `E3002` | Return & construction | Function may exit without a return value or struct constructor is missing fields. |
| `E3003` | Calls & indexing | Wrong argument count, out-of-range integer literal, or invalid indexing/call. |
| `E3004` | Traits & `@derive` | Missing trait implementation (`Eq`, `Ord`, `Display`, `Hash`, `Clone`, `Encode`, `Decode`) or `@derive` error. |
| `E3005` | Generics | Wrong number of type arguments, uninferrable type parameter, or unsatisfied `where` constraint. |
| `E3006` | Patterns & `match` | Non-exhaustive `match`, unreachable arm, or invalid pattern. |
| `E3007` | Constants & ranges | Invalid `const` expression, compile-time overflow, division by zero, or invalid cast. |
| `E3099` | Other semantics | Cyclic type/constant, non-`Clone` `@resource` captured in `Fn`, or rule violation for built-in traits/cleanup. |
| `E4001` | Moves & initialization | Use of a moved or uninitialized value, or moving out of an indexed element. |
| `E4002` | Mutability | Mutating an immutable binding, parameter, field, or shared `&` borrow, or `FnMut` call without `mut`. |
| `E4003` | Borrows & aliasing | Access or mutation during an active borrow, aliasing `&mut` arguments, or invalid return borrow. |
| `E4004` | Resources & `Copy` | Use of `@resource` after `dispose`, consumption requirement violation, or missing `Copy`. |
| `E4005` | Regions & raw pointers | Borrow from a `region` or local scope escapes or reaches a raw pointer (`addr(...)`). |
| `E5001` | `unsafe` | `unsafe` operation or `unsafe impl Sendable`/`Sync` without `capability unsafe` or an `unsafe` block. |
| `E5002` | Capabilities | Use of `filesystem`, `network`, `process`, or `stdio` without module capability, manifest grant, or `with (...)`. |
| `E5003` | FFI & target platform | Invalid C ABI type, `@repr(C)` error, missing `@link` binding, target-dependent restriction, or local shared-library mismatch / missing exported symbol. |
| `E5004` | Tasks & concurrency | Violation of `Sendable`, `Sync`, `Storable`, or task isolation in `spawn` / `Published<T>`. |
| `E5005` | `@no_alloc` | Heap allocation or call to an allocating or unannotated `extern` function inside a `@no_alloc` function or `impl` block. |
| `E9001` | Internal MIR2 verification | Internal invariant failure in `mir_verify` (compiler bug, not a user error). |
| `E9100` | Internal SSA lowering | Internal pipeline precondition failure in `ssa_lower` (compiler bug). |
| `E9101` | Internal SSA verification | Internal SSA IR invariant failure in `ssa_verify` (e.g. with `--verify-ssa`; compiler bug). |
| `W1001` | Warning | Unused local variable, parameter, or pattern/loop binding. |
| `W1002` | Warning | Unused import name (exempt for `@test`-contributing imports in test mode). |
| `W1003` | Warning | Unused private top-level function (with `dunder check --unused-functions`). |
| `W1004` | Warning | Unreachable code after a diverging statement or expression. |
| `W1005` | Warning | Unused `mut` on a local binding or parameter. |
| `W1006` | Warning | Discarded `Result`, `Option`, or `@resource` value. |
| `W1007` | Warning | Reserved: unused module `capability` declaration (not yet emitted to avoid false positives). |
| `W1008` | Warning | Suspicious operation (self-assignment or non-float self-comparison). |
