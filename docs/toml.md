# TOML configuration

`std.toml` parses configuration in Dunder and returns JSON for the same typed
reader as other data formats. No external parser or process is executed.

```dunder
import std.toml as toml
import std.json as json

fn main() {
    result := toml.parse("version = 1\n[worker]\nconcurrency = 4\n")
    if !result.ok { print(result.error); return }
    doc := json.Doc::parse_text(result.json)
    worker := doc.field(doc.root, "worker")
    count := doc.as_u64(doc.field(worker, "concurrency"))
    assert(count == .Some(4))
}
```

## API and errors

```dunder
pub struct ParseResult { ok: bool, error: string, json: string }
pub fn parse(input: string) -> ParseResult
```

A successful result has `ok = true`, an empty `error`, and a JSON object in
`json`. An error has `ok = false`, a diagnostic, and an empty `json`; a
partially parsed document is never exposed. Syntax and table errors report
1-based line and byte column numbers. Size errors may be rejected before any
source position has been read.

The caller reads files and validates its own schema: allowed field names,
timeout limits, paths, required fields, and the like. A valid TOML configuration
therefore need not be valid for a given application.

## Syntax and table identity

The grammar is based on [TOML 1.0](https://toml.io/en/v1.0.0). The parser
supports bare and quoted keys, dotted keys, tables, arrays of tables, inline
tables, nested arrays, comments, and the four string forms. Unicode escapes are
decoded before keys are compared. Empty quoted keys and keys containing dots,
colons, or escaped NUL retain their identity. LF and CRLF are supported; CRLF is
normalized to LF in multiline strings.

Duplicates and type conflicts are rejected. Implicit parent tables can be
declared later, whereas tables created via dotted keys cannot be redeclared
with a table header. Inline tables are closed recursively after the value. A
subsequent dotted key or table header may not extend them. Nested arrays of
tables use the most recent element at each level. Element order and field
insertion order are preserved.

The project's `dunder.toml` still uses the separately documented, scoped
[manifest grammar](dependencies.md). `std.toml` does not replace the manifest
schema or alter dependency resolution.

## JSON projection and exact numbers

Strings, booleans, arrays, and tables become the corresponding JSON values.
Integers never pass through floating-point. Leading plus signs and underscores
in decimals are stripped; binary, octal, and hexadecimal integers are written as
exact decimal numbers. The integers `0`, `+0`, and `-0` all produce the JSON
integer `0`; the float `-0.0` preserves its sign and floating-point type.
Negative integers support the full `i64` range. As an explicit extension,
positive integers are supported up to `18446744073709551615`, the full `u64`
range. Out-of-range values produce an error.

Floats retain a valid JSON spelling with a decimal point or exponent. `1.0` and
`1e0` therefore do not become the integer `1`. No binary floating-point
conversions or roundings are performed; large exponents remain text in the JSON
number. Use `json.Doc.raw_span` when the exact number spelling is needed.
`as_i64` and `as_u64` reject floating-point spellings even when the numeric
value is integral.

JSON lacks certain TOML types. These receive tagged objects instead of being
confused with plain strings, null, or integers:

| TOML value | JSON projection |
| --- | --- |
| `inf`, `+inf` | `{"$toml_float":"inf"}` |
| `-inf` | `{"$toml_float":"-inf"}` |
| `nan`, `+nan`, `-nan` | `{"$toml_float":"nan"}` |
| Local date | `{"$toml_date":"1979-05-27"}` |
| Local time | `{"$toml_time":"07:32:00.123456789"}` |
| Local date-time | `{"$toml_datetime":"1979-05-27T07:32:00"}` |
| Offset date-time | `{"$toml_datetime":"1979-05-27T07:32:00Z"}` |

Dates and times are validated, including month lengths, leap years, and offsets.
The date-time space or `t` separator is normalized to `T`, and `z` to `Z`. All
fractional digits are preserved. Year `0000` is preserved lexically; leap second
`:60` is explicitly rejected. The tags are a projection for configuration
reading, not a round-trip serialization of the TOML source text. An ordinary
TOML object can have the same field name; a future general writer will need a
richer type contract to reconstruct such distinctions.

## Limits and implementation

- At most 4 MiB of input.
- At most 100,000 nodes including root and implicit tables.
- At most 64 levels below the root; both an array of tables and its elements
  count as levels.
- At most 64 MiB of generated JSON, checked before allocating output.

TOML 1.1 extensions such as `\e`, `\xNN`, and times without seconds are not
included. The string parameter follows Dunder's UTF-8 contract; `sys.read_text`
rejects a file with invalid UTF-8 before the parser call.

`toml.ddr` coordinates source position and statement grammar. `toml/values.ddr`
parses strings and scalars. The opaque table arena in `toml/tree.ddr` owns key
identity, table definition state, sibling links, and JSON emission. Fields are
indexed per parent and decoded key; rendering follows sibling links and does not
need to scan the entire arena for every node.

`dunder run tests/suites/test_toml.ddr -- COMPILER` checks public results
against independent data oracles. `--runner TARGET=COMMAND` can add local Linux
runs, and `--toml-test DIR` uses a separately unpacked `toml-test` corpus.
