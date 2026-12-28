# AnTT generator (`mutantkit-antt`) [GENERATOR-ANTT]

Breaks code written in [AnTT](https://github.com/anthropics/rattle/tree/main/antt), a proof assistant whose files hold both the code and the proofs about it. It is the first example that breaks code a proof speaks about, so a proof can be judged by the engine like a test.

## How it reads code

Rank 2b with types ([GENERATOR-PARSER]): `antt tokens` prints every token with its exact bytes, its type and where its name was declared, from AnTT's own parser and type checker. The generator holds no grammar. Between tokens it reads only punctuation: brackets, `=`, `↦`, `|`, `;`, `λ` and braces, which say whether a name is matched on or is a value.

It refuses, and makes nothing ([SAFETY-INPUT]):

- a file AnTT reports an error in, because its tokens have no types and its mutants would go missing without a word;
- a token that is not in the file at the place AnTT says.

## What it breaks

Only the body of a declaration. A signature, a type, a record's fields and anything matched on stay as they are, because a statement that changed is a different statement.

| Id | Change |
| --- | --- |
| `core/constructor.swap` | a constructor → each other constructor declared in the same file with the same type |
| `core/operator.swap` | an infix operator → each other one declared in the same file with the same type, where this file names it |
| `core/variable.swap` | a variable → each other variable of the same type on the same line |
| `core/literal.integer` | `n` → `0`, `1`, `n + 1`, `n - 1` |
| `core/conditional.force` | a name that is a `Bool`, or a call in brackets that answers `Bool` → `true`, → `false` |

All are on by default. No name, operator or file is built in, apart from `Bool`, `true` and `false`.

An edit fits by type, but AnTT also checks that a function ends and that every case is covered, so a few do not compile. They are built before they are judged, and counted ([SCORE-HONEST]).

## Judging a proof with it

```bash
mutantkit run <project> <new-run-folder> antt .antt --source <the code> \
  --generator mutantkit-antt --antt <path to antt> \
  --build antt check <the code's library> --test antt check <the proof's library>
```

- **Survived:** the code is broken and every proof still checks, unchanged. The mutant is the evidence.
- **Killed:** a proof stopped checking. **That is not yet a kill for a proof** ([PROVER-OUTCOME]): its script may only have lost its way, and the statement may still be true of the broken code. Mending the script with the same edit, to tell the two apart, is not built.

## Tests

`src/osprey/packages/generator-antt/tests` runs over [recorded AnTT output](../../tests/fixtures/antt/README.md), because building AnTT is too slow for CI. The expected mutants were written by reading the source.
