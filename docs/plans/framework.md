# Framework plan

How [the framework spec](../specs/framework.md) gets built. Phases run in order; items inside a phase are independent unless one says otherwise.

## Phase R: remove Rust [ARCH-OSPREY-ONLY]

Completed and verified in `v0.3.0`: zero Rust remains in the tree and `make _lint` rejects any `.rs`, `Cargo.toml` or `Cargo.lock`.

## Phase 0: what Osprey must have first [DEPEND-OSPREY]

Process builtins (`#786`, `#787`, `#788`) and C FFI (`#795`, `#796`, `#798`) shipped in Osprey `0.48.0`/`0.49.0` and were verified in `v0.3.0`. Remaining 0.49.0 gaps, upstream issues and temporary workarounds live in [osprey-gaps.md](osprey-gaps.md).

## Phase 1: the model in code [MODEL-SOURCE]

- [ ] Delete the model package's own SHA-256 the release after [osprey#771](https://github.com/Nimblesite/osprey/issues/771) ships, and call the standard library's ([MODEL-MUTANT-ID])
- [ ] Generate the Osprey tdbin codec and the Osprey types from the `typediagram` CLI once [typeDiagram#96](https://github.com/Nimblesite/typeDiagram/issues/96) ships; program plugins then speak tdbin ([PROTOCOL-FRAMING])

## Phase 2: a walking skeleton, slow and correct

Core pipeline, safety, command runner, `list`/`run`/`report`, `elements-json` and `terminal` reporters, and conformance fixtures shipped in `v0.3.0`. Remaining:

- [ ] Windows: an agent running on Windows makes `make _ci` pass there, then CI gains a Windows job ([CI-PHASES])
- [ ] The same path check on every configuration path, with [CONFIG-FILE]
- [ ] `mutantkit.toml` replaces the arguments once a TOML decoder ships ([osprey#774](https://github.com/Nimblesite/osprey/issues/774), [CONFIG-FILE])
- [ ] Proofs of splice, score and lifecycle in Osprey's proof kernel, with a floor file that only goes up ([PROOF-ENGINE]). Waits for [osprey#775](https://github.com/Nimblesite/osprey/issues/775): no theorem can name a package's functions yet

## Phase 3: generators on first-party parsers [GENERATOR-PARSER]

Shared generator library (`generator-shared`), `generator-python` and conformance reporting shipped in `v0.3.0`. Remaining:

- [ ] One example generator over a first-party C interface, in process (rank 1, unblocked by Osprey 0.48.0/0.49.0): candidates Prism for Ruby and libclang for C, dynamically loaded from the project's toolchain rather than bundled; its spec declaring its rank, corpus, conformance run and a fixture project with known survivors ([GENERATOR-PARSER], [GENERATOR-EXAMPLES], [CONFORM-SUITE])
- [ ] `mutantkit.suppress.toml` (suppress by mutant id with mandatory reason, error on unmatched suppression) and equivalence-rule soundness corpus checks in generator conformance ([FILTER-SUPPRESS], [FILTER-ARID], [FILTER-EQUIV-RULES])

## Phase 4: fast [SCHED-SELECT]

`--jobs N` parallel workers on fibers shipped in `v0.3.0`. Remaining:

- [ ] `dart-test` and `flutter-test` runners with per-test coverage and selection ([RUNNER-SHIPPED])
- [ ] `osprey-test` runner, under GC, ARC and ownership ([RUNNER-SHIPPED])
- [ ] Test selection and ordering, stop at first kill ([SCHED-ORDER], [RUNNER-CAP-SELECT])
- [ ] `NoCoverage` from the baseline ([MODEL-COVERAGE])
- [ ] Seeded, stratified sampling and one-per-line ([SCHED-SAMPLE], [SCHED-PER-LINE])
- [ ] `--since <ref>` ([SCOPE-DIFF]); include and exclude globs ([SCOPE-FILES])
- [ ] The verdict cache ([INCR-CACHE])
- [ ] Trivial compiler equivalence where a runner can hash its artifact ([EQUIV-TCE])
- [ ] Runner conformance for each shipped runner ([CONFORM-SUITE])
- [ ] A benchmark against dart_mutant 0.5.1 on three real Dart packages: identical true survivors on every compiling mutant, wall time recorded in the repository ([MIGRATE-DART-MUTANT], [SCHED-SELECT])

## Phase 5: reports people act on [REPORT-SURVIVOR]

Offline `html` reporter (`mutation-report.html`) shipped in `v0.3.0`. Remaining:

- [ ] `junit`, `markdown` reporters ([REPORT-FORMATS]); `mutantkit report` rebuilds them from a run folder ([REPORT-EVENTS])
- [ ] Survivor tasks and `mutantkit run --mutant <id>` ([REPORT-AGENT])
- [ ] `--threshold` and `--ratchet` ([SCORE-THRESHOLD])
- [ ] Presets ([CONFIG-PRESET]); `mutantkit plugins`
- [ ] A learned generator as a separate program, with record and replay ([GENERATOR-LEARNED]); equivalence advice shown only as ordering, never as a predicted verdict ([EQUIV-ADVICE], [GOALS-NON])

## Phase 6: dart_mutant on MutantKit [MIGRATE-DART-MUTANT]

Done in the dart_mutant repository, by its own pull requests.

- [ ] dart_mutant's end-to-end fixtures pass against MutantKit's `dart` preset with identical true survivors on every compiling mutant ([CONFORM-SUITE])
- [ ] `dart_mutant` becomes the preset under its own name: its flags map to MutantKit's, and a retired flag is rejected with its replacement ([CONFIG-PRESET])
- [ ] A Dart generator written in Dart on the SDK's analyzer, speaking the contract, applying an operator only where Dart's types allow it; every default mutant of its corpus compiles ([GENERATOR-PARSER], [CONFORM-SUITE])
- [ ] Delete dart_mutant's `parser`, `mutators`, `mutation`, `runner`, `report` and `ai` modules ([MIGRATE-DART-MUTANT])
- [ ] `dart_mutant --runner osprey-test` on a Dart-flavor Osprey project, with [osprey-flutter](https://github.com/Nimblesite/osprey-flutter)'s `go_router` port as the first real target ([MIGRATE-DART-OSPREY])
- [ ] Homebrew, Scoop and the website keep working; the website's operator page is generated from the generator's operator list ([OPERATOR-DEFAULT-SET])

## Phase 7: Osprey on MutantKit [MIGRATE-OSPREY]

Dual-flavor `mutantkit-ospreyast` over `osprey --ast-json` (ML `.ospml` and Default `.osp`) and both conformance fixtures shipped in `v0.3.0`. Remaining (in the Osprey repository):

- [ ] The type-aware Osprey generator in the Osprey repository over `--ast-json`, with spans for every flavor ([GENERATOR-OSPREY])
- [ ] `osprey mutate` as the `osprey` preset ([MIGRATE-OSPREY], [CONFIG-PRESET])
- [ ] Generator conformance per flavor, and the Dart flavor compared with dart_mutant's `dart` generator on one corpus ([GENERATOR-OSPREY], [CONFORM-SUITE])
- [ ] A mutation score beside coverage for every package under `src/osprey/packages`, with a floor that only goes up ([MIGRATE-OSPREY], [SCORE-THRESHOLD])

## Later

- [ ] Classify synchronous fault signals in tests as `Killed` via a platform-neutral typed fault/signal-name field in `CommandEnd` (`docs/models/mutation.td`, model v3, [PROTOCOL-VERSION], [RUNNER-OUTCOME], [SCORE-HONEST]); until then, every signal death stays `RuntimeError` with zero OS signal numbers in the engine
- [ ] Schemata ([EXEC-SCHEMATA]), once a real project shows the build is the bottleneck
- [ ] `--matrix` and the subsumption-corrected score ([SCORE-SUBSUMED])
- [ ] An editor extension over the `events` stream ([REPORT-EVENTS])
- [ ] MutantKit run on itself in CI, with its own ratchet ([CONFORM-SUITE], [SCORE-THRESHOLD])

## Review leads

Remaining open leads from [engine-review-leads.md](engine-review-leads.md) and the `v0.3.0` release review:

- [ ] 2. `--build` is taken on trust: a build step that compiles nothing leaves false kills ([RUNNER-OUTCOME])
- [ ] 16. Speed: the events file is rewritten for every event (osprey#778), copies are made one after another, no test selection ([SCHED-SELECT])
- [ ] T7 (round-2 L-new-3). Model `stampUnchanged` (size + sub-second mtime fast path guarding whole-second stamps with `isCoarse`) explicitly in `proofs/MutantKit.lean` alongside `copyClean`'s full-hash assumption ([PROOF-ENGINE], [EXEC-WORKSPACE])
- [ ] L5 (round-2 NL4). `writeWithFreshMtime` advances file mtimes monotonically (+2 s per mutant) until [osprey#782](https://github.com/Nimblesite/osprey/issues/782) provides sub-second `setFileMtime`; long runs on one file can push mtimes minutes ahead of wall clock ([EXEC-WORKSPACE], [DEPEND-OSPREY])
- [ ] NL2. `sourceDrift` skips SHA-256 when `(size, ns-mtime)` matches and is non-coarse (`!isCoarse`), so a build/test that rewrites a discovered source file while forging both exact byte size and nanosecond mtime (`touch -r`) bypasses fast-path drift detection; tracked alongside T7 to model `stampUnchanged` explicitly in `proofs/MutantKit.lean` ([EXEC-WORKSPACE], [PROOF-ENGINE])
- [ ] NL3. `runList` keys its temporary scratch directory on `monotonicMillis ()` (so two concurrent `mutantkit list` runs on the same root in the same millisecond can collide on `makeDirExclusive`) and discards `cleanDir scratch`'s error ([SAFETY-CLEANUP], [CLI-COMMANDS])

