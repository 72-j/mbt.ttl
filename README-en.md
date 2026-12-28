# MoonTTL

MoonTTL is a high-performance RDF parsing and serialization library written in the MoonBit language. This project
is inspired by the excellent Oxttl library from the Rust ecosystem, aiming to provide a standardized, lightweight
semantic web data processing engine for the MoonBit ecosystem.


## Features

- **One-stop facade** (root package `thy1016/moonttl`, since 0.6.0): structured terms
  `Term` / `Triple` / `Quad` / `Literal` plus `parse_turtle` / `parse_trig` / `parse_ntriples`
  / `parse_nquads` / `parse_n3`, `check` (all diagnostics sorted by offset) and `format`
  (five syntaxes, expanded + pretty) — the default entry for "take the RDF data and go do
  something else" (see Quick Start below).
- **Multi-format Support**: Complete support for parsing and serialization of Turtle, TriG, N-Triples, N-Quads
and N3. Three dialects are shipped today: **N-Quads/N-Triples** (`gen_nquads`), **TriG/Turtle**
(`gen_trig`, Turtle enforced by a runtime dialect switch) and **N3** (`gen_n3v2`: formulas, rules,
operator predicates, collections, property lists).
- **RDF 1.2 Compatible**: Fully compliant with the latest RDF 1.2 international standard specification;
each dialect carries a syntax-version switch (`rdf12`: scalar-only escapes + directional language tags
`--ltr/--rtl`; the 1.1 side is opted out explicitly).
- **High Performance**: State-machine based lexer design. Dual lexers (MoonBit `Lexermoon` / C FFI `Lexerc`)
share one token alphabet and are pinned token-by-token (parity batteries); layered benchmarks cover
lexing / conversion / state machine / full engine.
- **Generator discipline**: all three dialects are generated from table/TOML data (the generated contract is
Trait / enum / Context wired through Actions / EffectHandler / Supervisor); generated `*.mbt` files are
never hand-edited and are protected by byte-for-byte golden gates.
- **Lightweight**: Focused on core parsing functionality with minimal dependencies.

## Installation

Make sure you have the MoonBit toolchain installed in your environment.

Add the dependency to your `moon.mod` (TOML form):

```toml
name = "your_username/your_project"
version = "0.1.0"

import {
  "thy1016/moonttl@0.6.0",
}
```

Then run `moon update` to resolve the dependency.

## Quick Start: the Facade (root package `thy1016/moonttl`)

For "take the RDF data and go do something else", use the root-package facade:
**structured terms + one-stop entry points for all five syntaxes**, with 1-based line/column in errors.
Lexing, parsing, validation and serialization are reused from the `gen_*` packages — the facade only
assembles "internal zero-copy pipeline → owned-string data model" and translates error locations; it adds
no dialect semantics of its own. Fine-grained control (lenient mode / dialect switches / span-level zero copy)
stays in the `gen_*` packages.

Data model (owned strings, no borrowing from the input buffer):

- `Term`: `Iri(String)` / `BlankNode(String)` / `Literal(Literal)` / `TripleTerm(Triple)` / `Variable(String)`
- `Triple { subject, predicate, object }`; `Quad { subject, predicate, object, graph : Term? }` (`None` = default graph)
- `Literal { value, datatype, language : String?, direction : BaseDirection? }` (`datatype` is always present;
  a simple literal is `xsd:string`; constructors `Literal::new` / `::typed` / `::lang`)
- `Syntax`: `Turtle` / `TriG` / `NTriples` / `NQuads` / `N3`; error type `MoonttlError::{Parse(message, line, column, offset), Term(message)}`

```moonbit
// Parse: one entry point per syntax (Turtle / TriG / N3 accept `base` to resolve relative IRIs)
let quads = @moonttl.parse_turtle("@prefix ex: <http://e/> .\nex:s ex:p \"v\"@en .")
// quads(0).object == Literal{ value: "v", language: Some("en"), … }

// Check: collect every diagnostic at once (sorted by offset; empty = valid) — for editors / CI --check
let issues = @moonttl.check(text, syntax=@moonttl.Syntax::TriG)
for issue in issues {
  println(issue.to_string()) // "line 2, column 9: Raw line break in short string literal"
}

// Format: five syntaxes; default = expanded form (full IRIs / N-Triples terms), pretty = human-readable (Turtle / TriG only)
let nquads = @moonttl.format(quads, syntax=@moonttl.Syntax::NQuads)
let turtle = @moonttl.format(quads, prefixes=[("ex", "http://e/")], pretty=true)
```

Semantics:

- **Parse results**: prefixed names are expanded via `@prefix`, relative references resolved against
  `@base` / `base`, literal escapes decoded, numbers / booleans expanded to typed literals, anonymous nodes
  and collections get materializer-synthesised labels (`_:genid<offset>`, stable within a document).
  The parenthesised shell `<<( s p o )>>` is a triple term; the bare shell `<< s p o >>` is reifier syntax
  (it yields an `rdf:reifies` statement, not a term).
- **Locations**: `parse_*` raises the **first** (lowest-offset) error; `check` returns them all. Assembly-layer
  light-validation errors (undeclared prefix / lexical surface / raw line break in a short string) point at the
  **token**; materializer deep-validation errors (escapes / langtag / relative IRI without base) carry no
  position inside the pipeline and fall back to the **start of the enclosing statement**. A raw line break inside
  a literal counts as a line (editor's view).
- **Lossless guarantee**: graph names only in TriG / N-Quads, variables only in N3 — anything else raises
  `MoonttlError::Term`; invalid terms (forbidden IRI characters / non-absolute IRI / blank-node label /
  variable name / language tag / direction without tag) are rejected the same way, never silently degraded.
- **Pretty output**: the `TurtlePrettySerializer` layout contract — prefix abbreviations + subject grouping +
  `a` abbreviation + collection sugar + bnode inlining (sugar only in the last predicate position of a
  subject block; other structural objects degrade to labelled blocks); term spellings are verbatim
  (numeric / boolean sugar is not re-introduced).

## Command Line Tool

### Parse from String
```bash
moon run src/cmd/main -- "<http://example.org/s> <http://example.org/p> <http://example.org/o> ."
```
### Parse from File
```bash
echo '<http://example.org/s> <http://example.org/p> <http://example.org/o> .' > test.nq
moon run src/cmd/main -- -f test.nq
```
### Verbose Output Mode
```bash
moon run src/cmd/main -- -v -f test.nq
```
## Command Line Options

- -f, --file <path> - Specify input file path
- -v, --verbose - Enable verbose output mode
- <input> - Direct N-Quads format string input

## N-Quads Format Specification

N-Quads is a compact RDF quad format with one statement per line:

<subject> <predicate> <object> <graph> .

The graph part is optional and defaults to the default graph.

Examples:
```
<http://example.org/s> <http://example.org/p> <http://example.org/o> .
<http://example.org/s> <http://example.org/p> "literal" <http://example.org/g> .

```

## Example Code
```moonbit
// Facade (recommended): one-stop entry for all five syntaxes, 1-based line/column in errors
let text = "<http://example.org/s> <http://example.org/p> <http://example.org/o> ."
let quads = @moonttl.parse_nquads(text)
for quad in quads {
  println(quad.to_string())
}

// Engine level (for fine-grained control): lexer → state machine → materializer, three independent stages
let data = @utf8.encode(text).to_array()
let engine = @gen_nquads.NQuadsEngine::from_bytes(data)
let slice = @gen_nquads.SliceParser::new(engine, data)
let (quad_spans, parse_errors) = slice.parse_all()
let (emits, mat_errors) = @gen_nquads.materialize_all(quad_spans)
```

## User Guides (`guides/`)

User-facing guides for the RDF text formats (Chinese, three dialects with an identical page layout and
per-page navigation): entry point = [`guides/README.md`](./guides/README.md) — syntax · term reference ·
datatypes · cross-format comparison for N3 / TriG / N-Quads.
When reading code comments, commit messages or CI errors, start with
[`guides/terminology.md`](./guides/terminology.md) (jargon → plain-language glossary).
The guides are original text under this project's Apache-2.0; the W3C test **corpora** in `./.rdf-tests/**`
carry their own license — see [`.rdf-tests/README.md`](./.rdf-tests/README.md).

## Project Structure

```
src/
├── *.mbt             # Facade (root package thy1016/moonttl): structured terms + parse_* / check / format
├── gen_nquads/       # N-Quads / N-Triples parser (generated contract + user layer; lexers, materializer, serializer, suites)
├── gen_trig/         # TriG / Turtle parser (same layout; TriG superset + Turtle dialect switch)
├── gen_n3v2/         # N3 parser (same layout; formulas, rules, quantification, paths, @keywords)
├── cmd/main/         # Command line tool (`moon run src/cmd/main -- <file>`)
├── examples/         # Runnable examples for the three dialects: nquads / trig / n3
└── bench/            # Benchmark programs
```

Each dialect package additionally hosts a `quicktest/` directory (a resident QuickMachine
gate: table-driven model-execution cross-check). Each dialect package carries the same five-volume documentation set (`const.md` red lines /
`spec.md` structural facts / `adr.md` decisions / `todo.md` roadmap / `ctx.md` working context;
`gen_n3v2` additionally ships a one-page `architecture.md`). The generation surface lives in the
outer repository under `rdf` and `skelgen`.

## Example Programs

### Parse N-Quads File

Run the example program:

moon run src/examples/nquads

Sample output:

```text
Written N-Quads content to: ./example.nq

=== Parsing N-Quads ===
Parsed 3 quads

=== Materializing ===
Materialized 3 quads

=== Serialized Output ===
<http://ex.org/s1> <http://ex.org/p1> <http://ex.org/o1> .
…

=== Summary ===
Total quads: 3
Parse errors: 0
Materialize errors: 0
```

This example demonstrates:

- Creating N-Quads content from strings and writing to a file
- Reading from a file and parsing as binary data
- Using lexer and state machine to parse RDF quads
- Error handling and result summarization

### Parse TriG Files (graph blocks / GRAPH / Turtle dialect)

```bash
moon run src/examples/trig
```

Eight cases cover: default graph basics, `@prefix` / `@base`, named graphs and the `GRAPH` keyword,
collections with nesting, relative IRIs resolved against the base, the **Turtle dialect** (graph
blocks rejected), serializer knobs (Strict / Drop) and `@`-style directives. Pipeline:
`TrigEngine::from_bytes` → `TrigSliceParser` → `TrigMaterializer` → `TrigSerializer`.

### Pretty Turtle Serialization (`TurtlePrettySerializer`)

`TrigSerializer` is the expanded form (full IRIs, one triple per line = the canonical
exchange form). For human-readable output (prefix abbreviations, subject grouping, blank-node
inlining, collection sugar, `a` abbreviation) use `TurtlePrettySerializer`:

```moonbit
let ser = @gen_trig.TurtlePrettySerializer::new(
  prefixes=[("ex", "http://example/")],  // caller-supplied table (no implicit defaults)
)
let out = ser.serialize(quads)  // layout contract pinned by golden jars; verify=true enables self-check
```

The layout contract (blank line between subject blocks, 4-space indent, code-point order over
full IRIs, verbatim literals, conservative local-part validation falling back to full IRIs) is
pinned byte-for-byte by golden jars; `verify=true` re-parses the output and checks isomorphism.
Safety clauses: `a` only at top level with non-blank-node objects, collection sugar only in
statement-final predicate position, blank nodes analyzed with document-level scoping.

### Parse N3 Files (formulas / rules / operators / `@keywords`)

```bash
moon run src/examples/n3
```

Six cases cover: plain triples, `@prefix` + `@base`, **formulas `{ ... }` with rules `=>`**,
**collections `( ... )` and property lists `[ ... ]`** (fresh `_:genid*` nodes),
**operator predicates `=>` / `<=` / `=`**, and `@keywords a .` with `a` → `rdf:type`. Pipeline:
`N3Engine::from_bytes` → `N3SliceParser` → `N3Materializer` → `N3Serializer`.

### Tests and Verification

```bash
moon test                     # whole module: 618/618 (default); --target native 633/633
moon test src/gen_nquads      # 194/194 (W3C N-Quads 89/89, rdf12-nt 29/29, rdf12-nq 27/27, ntriples 72/72, c14n 41/41 ×2)
moon test src/gen_trig        # 133/133 (rdf-trig 357/357, rdf-turtle 316/316, rdf12-trig 36/36, rdf12-turtle 75/75)
moon test src/gen_n3v2        # 136/136 (turtle 316/316, rdf12-turtle 75/75, N3Tests neg 23ok/0miss + pos+eval 205 clean)
```

Every dialect's **generated artifact** (`nquads.mbt` / `trig.mbt` / `n3.mbt`) is protected by a golden
gate: the banner timestamp is pinned, the regenerated code is formatted with the toolchain `moon fmt`
and must match the checked-in artifact **byte for byte**, repeatedly (`n3.mbt` is guarded by the G9
gate of `rdf/n3gen`).

## W3C Test Suite

This project integrates official test cases from the W3C RDF Tests Community Group to verify parser compliance
with RDF 1.1/1.2 specifications.

### Test Suite Usage

Test corpora are located in the `./.rdf-tests/**` directory (top-level dot directory: kept in the
repository, excluded from the published package), containing the following test categories:

- N-Quads tests: Verify correctness of N-Quads format parsing
- Syntax tests: Test handling of various valid and invalid syntax
- Negative tests: Verify correct error reporting for erroneous input

### Running Tests

# Run all tests
moon test

# Run one dialect package
moon test src/gen_nquads

### License Declaration

Test files in the W3C test suite are distributed under either of two licenses, and licensees may choose one:

- W3C 3-clause BSD License - Allows modification and integration into development tools, but prohibits making
  performance claims or specification conformance declarations about modified test assertions.

- W3C Test Suite License - Requires test files to remain unmodified for making performance claims publicly.

This project uses these test cases under the BSD license for development testing and CI regression testing, with
adaptations to the test framework as needed. For complete copyright terms, please refer to the W3C Test Suites
Licenses (https://www.w3.org/Consortium/Legal/2008/04-testsuite-license) official page.

**Corpus location & license split**: the test corpora live in `./.rdf-tests/**` (a top-level dot directory ⇒
**kept in the repo, excluded from the published package**); third-party corpora there are covered by their
**own W3C dual license** (full terms in `.rdf-tests/LICENSE.md` and `.rdf-tests/**/LICENSE*`) and are
**not** covered by this project's Apache-2.0.

**Unmodified-source statement**: the upstream test files are **byte-for-byte unmodified** (the migration only
moved them; integrity is anchored by `.rdf-tests/SHA256SUMS` and checked by `ci/release-check.sh`); the only
derived files are `all_combined.nq` / `all_combined_nt.nt` (script-concatenated); the corpus is a **subset**
(see `.rdf-tests/README.md` → Modifications & attribution).

**No-endorsement statement**: the pass counts listed below are **our own test results**; they do not imply
W3C certification or endorsement, and the W3C name and trademarks must not be used in advertising or publicity.

### Test Coverage

Current W3C test suite coverage:

  Test Category             Total    Passed    Status
━━━━━━━━━━━━━━━━━━━━━━━━  ━━━━━━━  ━━━━━━━━  ━━━━━━━━━━━━━━━
  N-Quads (sections)        89       89        ✅ All Passed
────────────────────────  ───────  ────────  ───────────────
  N-Triples (file loop)     72       72        ✅ All Passed
────────────────────────  ───────  ────────  ───────────────
  rdf12-nt / rdf12-nq       29 / 27  29 / 27   ✅ All Passed
────────────────────────  ───────  ────────  ───────────────
  TriG / Turtle             357/316  357/316   ✅ All Passed
────────────────────────  ───────  ────────  ───────────────
  rdf12-trig / -turtle      36 / 75  36 / 75   ✅ All Passed
────────────────────────  ───────  ────────  ───────────────
  N3Tests (neg / pos+eval)  23ok / 205clean  23ok / 205clean  ✅ All Passed

  ## Performance Benchmark

  ### Benchmark Environment

   Item         Version/Description
  ━━━━━━━━━━━  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
   CPU          Intel/AMD (Test Environment)
  ───────────  ──────────────────────────────
   Memory       8GB+
  ───────────  ──────────────────────────────
   Test File    1000 N-Quads (~100KB)

  ### Performance Comparison

  Same machine, same profile (2026-09-25, Ryzen 7 5700G, `--target native --release`, in-process,
  parsing face only; reproduction conditions and history in `perf-review.txt`):

  ```
   Implementation          Time/Quad
  ━━━━━━━━━━━━━━━━━━━━  ━━━━━━━━━━━
   MoonTTL (MoonBit)     0.00057 ms
  ────────────────────  ───────────
   Oxigraph 0.5.11 (Rust) 0.00077 ms
  ```

  How to read it: the counterpart **only parses**; this implementation does **parsing + four-gate
  deep validation + materialization (no graph building)** — more work, still faster (≈1.35×).

  ### Running Benchmark Tests

  ```bash
  cd src/bench
  ./run_all.sh
  ```
  ### Performance Optimization Features

  - Zero-copy design: Lexer uses byte array slices to avoid unnecessary memory allocation
  - State machine driven: Uses finite state machine for syntax parsing, ensuring O(n) time complexity
  - Lookahead parsing: reduce function call overhead
  - Batch materialization: Validation and materialization are separated, supporting batch processing
  - Error recovery: Automatically skips the current line on error, continuing to parse subsequent content

## Contributing Guidelines

Contributions of code, bug reports, and suggestions are welcome!

1. Fork the repository
2. Create your feature branch (git checkout -b feature/amazing-feature)
3. Commit your changes (git commit -m 'Add some amazing feature')
4. Push to the branch (git push origin feature/amazing-feature)
5. Open a Pull Request

## Development Environment Setup

# Clone the repository
git clone https://github.com/72-j/mbt.ttl.git
cd mbt.ttl

# Install dependencies
moon update

# Run tests
moon test

# Build the project
moon build

## License

This project is licensed under the Apache License 2.0 ([LICENSE](./LICENSE) or
<http://www.apache.org/licenses/LICENSE-2.0>).

## Contributions

Unless you indicate otherwise, any contributions you intentionally submit for inclusion in MoonTTL
shall be licensed under Apache-2.0, without any additional terms or conditions.

## Acknowledgments

- Oxttl (part of https://github.com/oxigraph/oxigraph) - Excellent RDF library in the Rust ecosystem, providing
  important design references for this project

- W3C RDF Tests Community Group (https://github.com/w3c/rdf-tests) - Providing standard test cases
- MoonBit (https://moonbitlang.cn/) - Providing excellent programming language and toolchain

## Related Links

- RDF 1.2 Specification (https://www.w3.org/TR/rdf12-concepts/)
- N-Quads Specification (https://www.w3.org/TR/n-quads/)
- Turtle Specification (https://www.w3.org/TR/turtle/)
- MoonBit Documentation (https://docs.moonbitlang.com)

## Measured Performance (2026-09-23) & Comparison Caveats

- **Local measurement** (`--target native --release`, 10k corpus): **6.137 ms / 1.630M triples·s⁻¹**
  (0.000614 ms/triple).
- **Same machine, same profile (2026-09-25, Ryzen 7 5700G, in-process, parsing face only)**: this
  implementation **0.00057 ms/triple** (5.697 ms @10k) vs **Oxigraph 0.5.11 0.00077 ms/triple**
  (7.689 ms @10k) ⇒ **≈1.35×**. Reading matters: the counterpart only parses, while this
  implementation parses + runs four-gate deep validation + materialization (no graph building) —
  it does more and is still faster. The old "≈3.3×–3.5×" narrative was based on Oxigraph's
  **published figure of 0.0020** (500k corpus, different machine); the local counterpart runs 2.6×
  faster than that figure, so it no longer represents the counterpart. Reproduction conditions in
  `perf-review.txt`.
- **Single source of truth**: numbers, criteria and reproduction conditions (target / cold cache /
  commands / machine fingerprint) live in `perf-review.txt`; this README only quotes them.
