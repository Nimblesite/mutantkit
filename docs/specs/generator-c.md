# C generator specification (`mutantkit-c`) [GENERATOR-C]

An example Rank 1 generator proving MutantKit's in-process C-interface path over the language's own compiler library ([GENERATOR-PARSER], [GENERATOR-EXAMPLES], [CONFORM-SUITE]).

## Parser rank and dynamic loading

- **Rank 1:** first-party C front end in process via [`libclang`](https://clang.llvm.org/doxygen/group__CINDEX.html), with full C type information (`clang_getCursorType`, `clang_getCanonicalType`, `clang_getCursorResultType`).
- **No bundled library:** `mutantkit-c` links dynamically against the host toolchain's `libclang` shared library (`libclang.dylib` on macOS Command Line Tools, `libclang.so` on Linux) rather than statically linking or vendoring LLVM. Runtime `dlopen`/`dlsym` selection and `@linkdir` rpath embedding are tracked in [osprey#820](https://github.com/Nimblesite/osprey/issues/820) ([DEPEND-OSPREY]).
- **Shared contract:** links `@mutantkit/generator-shared` for protocol framing, path/hash/UTF-8 verification, mutant identity, inline comment suppressions, token-boundary separation, compile-share conformance, and equivalence soundness ([GENERATOR-SHARED]).

## Default operators and type-aware guards

All nine default `core/` operators ([OPERATOR-DEFAULT-SET]) are implemented in `src/osprey/packages/generator-c`:

- `core/arithmetic.swap` (`+`↔`-`, `*`↔`/`, `%`→`*`): uses `libclang`'s canonical operand types to skip pointer-minus-pointer (`p - q` → `p + q`) and integer-plus-pointer (`1 + p` → `1 - p`) edits that cannot compile in C.
- `core/relational.boundary` (`<`↔`<=`, `>`↔`>=`) and `core/relational.negate` (`==`↔`!=`, `<`→`>=`, `>`→`<=`, `<=`→`>`, `>=`→`<`).
- `core/logical.swap` (`&&`↔`||`), `core/literal.boolean` (`true`↔`false`), `core/conditional.force` (`if (cond)` → `1` / `0`).
- `core/unary.remove` (`!x`→`x`, `-x`→`x`): skips pointer operands (`!ptr` in integer contexts) and preserves token boundaries (`return-x;` → `return x;`).
- `core/return.default`: mutates `return expr;` to `return 0;` only when the enclosing function's canonical return type accepts `0` (arithmetic, `_Bool`, enum, or pointer; never `void` or `struct`/`union` records), skipping redundant `0`, `false`, `NULL`, and `bool` `true` literals.
- `core/call.remove`: replaces standalone call statements whose return value is unused with `(void)0`.

Macro bodies are skipped naturally because `clang_tokenize` tokenizes only main-file spelling tokens (`#define` bodies do not produce main-file expression operator tokens). Files with any `CXDiagnostic_Error` or `CXDiagnostic_Fatal` diagnostic are refused with `GeneratorRefused` ([SCORE-HONEST]).

## Arid and equivalence filters

Arid ([FILTER-ARID]) and equivalence ([FILTER-EQUIV-RULES]) rules:

- **Arid (`logging-call`):** standalone `printf`, `fprintf`, `puts`, `putchar`, and `perror` statements are emitted as `Ignored(Arid("logging-call"))`.
- **Equivalence (`unreachable-block`):** mutants inside `if (0)` or `if (false)` branches are emitted as `Ignored(Equivalent)` only for braced blocks or simple single statements containing no `CXCursor_LabelStmt` (`goto`), `CXCursor_CaseStmt` (`case`), or `CXCursor_DefaultStmt` (`default`) jump targets. Soundness is proved in `generator-c/tests/conformance_e2e.ospml` by compiling and executing every `Equivalent`-skipped mutant and checking counterexamples (`goto`, `switch` `case`/`default`, and braceless nested control statements) stay active.

## Conformance corpus and fixture

Conformance ([CONFORM-SUITE]):

- **Compile-share corpus:** `src/osprey/packages/generator-c/tests/conformance_e2e.ospml` compiles every default mutant across `tests/fixtures/conform/c/project/pricing.c` and multi-construct C corpora via `cc -std=c11 -fsyntax-only` (0.0% compile error rate).
- **Known-survivors fixture:** `tests/fixtures/conform/c/` is executed end to end by `mutantkit run` (`--build cc -std=c11 -o test_pricing pricing.c test_pricing.c`, `--test sh test.sh`) and proved independently by `scripts/conform-oracle.py` in `scripts/test-model-roundtrip.sh`.
