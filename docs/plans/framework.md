# Framework plan

How [the framework spec](../specs/framework.md) gets built. Phases run in order; items inside a phase are independent unless one says otherwise.

## Phase 0: what Osprey must have first [DEPEND-OSPREY]

- [ ] **Blocker:** `killProcess` ships in a released Osprey ([osprey#765](https://github.com/Nimblesite/osprey/issues/765)). No engine code before this: a deadline that cannot kill is not a deadline ([RUNNER-TIMEOUT])
- [ ] Probe, with a throwaway program on the released compiler, and file an Osprey issue with a repro for each one that fails:
  - [ ] 16 fibers each driving a `runArgv` child, output captured, for ten minutes, with no leaked process or handle ([EXEC-WORKERS])
  - [x] Copy a 10,000-file tree with `listDir` and the byte file functions, and time it against `cp -R` ([EXEC-WORKSPACE]): passes on 0.46.2, byte-identical, 1.83 s against 1.96 s
  - [x] SHA-256 of a file from the standard library ([MODEL-SOURCE-FILE]): missing, [osprey#771](https://github.com/Nimblesite/osprey/issues/771)
  - [x] A child process dies when its Osprey parent is killed with `SIGKILL` ([SAFETY-CLEANUP]): it does not, [osprey#770](https://github.com/Nimblesite/osprey/issues/770)
- [x] Ask typeDiagram for an Osprey tdbin codec, or confirm one exists; until then program plugins use `--protocol json` ([PROTOCOL-FRAMING]): no Osprey target at all, [typeDiagram#96](https://github.com/Nimblesite/typeDiagram/issues/96)
- [x] Ask Osprey for per-test coverage from `osprey test` ([RUNNER-CAP-PERTEST]); `osprey-test` works without it, slower: [osprey#772](https://github.com/Nimblesite/osprey/issues/772)
- [x] Pick the registry scope and package names, and pin the compiler in `scripts/osprey-version` with its SHA-256 ([DEPEND-OSPREY-PIN]): `@mutantkit`, 0.46.3

## Phase 1: the model in code [MODEL-SOURCE]

- [ ] `make _models` generates Osprey types (`src/osprey/packages/model`) and Rust types (`src/toolchain/crates/mutantkit-model`) from [mutation.td](../models/mutation.td); CI fails when generated code is stale. The Osprey half needs [typeDiagram#96](https://github.com/Nimblesite/typeDiagram/issues/96)
- [ ] Mutant ids ([MODEL-MUTANT-ID]) in Osprey and Rust, with one shared table of inputs and expected ids that both must reproduce
- [ ] JSON and tdbin round-trip tests for every message, each language reading what the other wrote ([PROTOCOL-MESSAGES])

## Phase 2: a walking skeleton, slow and correct

The smallest thing that gives a true verdict: one worker, the `command` runner, a generator that reads mutants from a file.

- [ ] CI grows to the three phases, on Linux, macOS and Windows ([CI-PHASES])
- [ ] Workspace copy, splice, restore ([EXEC-WORKSPACE]); a test that kills the engine mid-run and finds the project untouched ([SAFETY-SOURCE-UNTOUCHED]) and no process left ([SAFETY-CLEANUP])
- [ ] The `command` runner with a deadline that kills the process tree ([RUNNER-COMMAND], [RUNNER-TIMEOUT])
- [ ] Baseline, and a red baseline stopping the run ([EXEC-PIPELINE])
- [ ] Statuses and score ([SCORE-DEFINITION], [SCORE-INVALID], [SCORE-HONEST])
- [ ] `mutantkit run`, `list`, exit codes ([CLI-COMMANDS], [CLI-EXIT]); `mutantkit.toml` ([CONFIG-FILE])
- [ ] `elements-json` and `terminal` reporters ([REPORT-ELEMENTS]); the JSON validates against the published schema
- [ ] Proofs of splice, score and lifecycle in Osprey's proof kernel, with a floor file that only goes up ([PROOF-ENGINE])
- [ ] The first end-to-end fixture: a project in plain shell with a known set of survivors ([CONFORM-SUITE])

## Phase 3: the tree-sitter generator and the Dart pack [GENERATOR-TREESITTER]

- [ ] The generator as a Rust program plugin: load a pack, run its queries, emit mutants ([GENERATOR-CONTRACT], [PROTOCOL-FRAMING])
- [ ] Pack format: `operators.toml`, queries, arid rules, suppression comments, equivalence rules ([FILTER-ARID], [FILTER-SUPPRESS], [FILTER-EQUIV-RULES])
- [ ] The `dart` pack: every operator dart_mutant has today, each under a stable id, `core/` where it is generic and `dart/` where it is not ([OPERATOR-DEFAULT-SET])
- [ ] dart_mutant's Rust is ported here, not rewritten: its MIT licence and authorship are kept in `NOTICE.md`
- [ ] Generator conformance over a Dart corpus ([CONFORM-SUITE])
- [ ] A second pack in an unrelated language (Python or Go), written only as data. If it needs a change to the generator's code, the pack format is wrong: fix the format

## Phase 4: fast [SCHED-SELECT]

- [ ] `--jobs N` workers on fibers ([EXEC-WORKERS])
- [ ] `dart-test` and `flutter-test` runners with per-test coverage and selection ([RUNNER-SHIPPED])
- [ ] `osprey-test` runner, under GC, ARC and ownership ([RUNNER-SHIPPED])
- [ ] Test selection and ordering, stop at first kill ([SCHED-ORDER])
- [ ] `NoCoverage` from the baseline ([MODEL-COVERAGE])
- [ ] Seeded, stratified sampling and one-per-line ([SCHED-SAMPLE], [SCHED-PER-LINE])
- [ ] `--since <ref>` ([SCOPE-DIFF]); include and exclude globs ([SCOPE-FILES])
- [ ] The verdict cache ([INCR-CACHE])
- [ ] Trivial compiler equivalence where a runner can hash its artifact ([EQUIV-TCE])
- [ ] Runner conformance for each shipped runner ([CONFORM-SUITE])
- [ ] A benchmark against dart_mutant 0.5.1 on three real Dart packages: same survivors, wall time recorded in the repository

## Phase 5: reports people act on [REPORT-SURVIVOR]

- [ ] `html`, `junit`, `markdown`, `events` reporters ([REPORT-FORMATS]); `mutantkit report` rebuilds them from a run folder ([REPORT-EVENTS])
- [ ] Survivor tasks and `mutantkit run --mutant <id>` ([REPORT-AGENT])
- [ ] `--threshold` and `--ratchet` ([SCORE-THRESHOLD])
- [ ] Presets ([CONFIG-PRESET]); `mutantkit plugins`
- [ ] A learned generator as a separate program, with record and replay ([GENERATOR-LEARNED]); equivalence advice shown only as ordering ([EQUIV-ADVICE])

## Phase 6: dart_mutant on MutantKit [MIGRATE-DART-MUTANT]

Done in the dart_mutant repository, by its own pull requests.

- [ ] dart_mutant's end-to-end fixtures pass against MutantKit's `dart` preset with identical survivors
- [ ] `dart_mutant` becomes the preset under its own name: its flags map to MutantKit's, and a retired flag is rejected with its replacement
- [ ] Delete dart_mutant's `parser`, `mutators`, `mutation`, `runner`, `report` and `ai` modules
- [ ] `dart_mutant --runner osprey-test` on a Dart-flavor Osprey project, with [osprey-flutter](https://github.com/Nimblesite/osprey-flutter)'s `go_router` port as the first real target ([MIGRATE-DART-OSPREY])
- [ ] Homebrew, Scoop and the website keep working; the website's operator page is generated from the pack

## Phase 7: Osprey on MutantKit [MIGRATE-OSPREY]

Done in the Osprey repository.

- [ ] The Osprey generator over `--ast-json`, with spans for every flavor ([GENERATOR-OSPREY])
- [ ] `osprey mutate` as the `osprey` preset
- [ ] Generator conformance per flavor, and the Dart flavor compared with the tree-sitter `dart` pack on one corpus
- [ ] A mutation score beside coverage for every package under `src/osprey/packages`, with a floor that only goes up

## Later

- [ ] Schemata ([EXEC-SCHEMATA]), once a real project shows the build is the bottleneck
- [ ] `--matrix` and the subsumption-corrected score ([SCORE-SUBSUMED])
- [ ] An editor extension over the `events` stream
- [ ] MutantKit run on itself in CI, with its own ratchet
