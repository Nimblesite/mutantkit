# Framework plan

How [the framework spec](../specs/framework.md) gets built. Phases run in order; items inside a phase are independent unless one says otherwise.

## Phase R: remove Rust [ARCH-OSPREY-ONLY]

Rust is banned. Nothing is added to `src/toolchain/`; each crate is replaced in Osprey, proved by the same end-to-end tests and fixtures, and deleted in the same commit as its replacement lands.

- [x] `mutantkit-ospreyast` → an Osprey program over `osprey --ast-json` (`src/osprey/packages/generator-osprey`); its e2e tests and the Osprey conformance fixture pass unchanged against the port, and the legacy Rust crate is deleted ([GENERATOR-OSPREY]) (8d98ad1, fa636d9)
- [x] The `python` example generator in Osprey over the project interpreter's `ast` (rank 2b), on the shared generator library; `tests/fixtures/conform/python` and every list and run step of the round trip pass on it with the same survivors ([GENERATOR-EXAMPLES], [GENERATOR-SHARED], [CONFORM-SUITE]) (ede2f27, 375ae10)
- [x] `mutantkit-treesitter`, `packs/` and every Dart fixture that needs them deleted, in the commit after the `python` generator lands; nothing in this repository parses Dart ([GENERATOR-PARSER], [GENERATOR-EXAMPLES]) (ce57dfc)
- [ ] `mutantkit-exec` → Osprey's process builtins when osprey#786, #787 and #788 ship; its e2e cases become engine tests ([RUNNER-COMMAND-EXEC])
- [x] `mutantkit-model` deleted; the round trip is Osprey against the shared conformance corpus, and the helper's tests assert its exact status JSON ([MODEL-SOURCE])
- [ ] `Cargo.toml`, the Rust CI jobs, clippy, `cargo-llvm-cov` and the Rust coverage floor deleted; the version moves to the Osprey package manifest ([RELEASE-VERSION]); `make _lint` fails on any `.rs` or `Cargo.toml` in the tree

## Phase 0: what Osprey must have first [DEPEND-OSPREY]

Full 0.47.0 gap list, upstream issues and temporary workarounds live in [osprey-gaps.md](osprey-gaps.md).

- [ ] Delete `mutantkit-exec` and run/kill from Osprey ([RUNNER-COMMAND-EXEC]): 0.47.0 shipped process-group `killProcess` ([osprey#765](https://github.com/Nimblesite/osprey/issues/765)) and parent-death cleanup ([osprey#770](https://github.com/Nimblesite/osprey/issues/770)), still blocked on killable `argv`+`cwd` with file/null stdio and no pipe hang ([osprey#786](https://github.com/Nimblesite/osprey/issues/786)), new-session descendants ([osprey#787](https://github.com/Nimblesite/osprey/issues/787)), and exit-vs-signal status ([osprey#788](https://github.com/Nimblesite/osprey/issues/788)). Worked around until then (787b8d1)
- [ ] Unblock Rank 1 in-process C-interface generators when C FFI ships multi-parameter externs, structs by value, and pointer reads ([osprey#795](https://github.com/Nimblesite/osprey/issues/795), [#796](https://github.com/Nimblesite/osprey/issues/796), [#798](https://github.com/Nimblesite/osprey/issues/798), [GENERATOR-PARSER])

## Phase 1: the model in code [MODEL-SOURCE]

- [ ] Delete the model package's own SHA-256 the release after [osprey#771](https://github.com/Nimblesite/osprey/issues/771) ships, and call the standard library's ([MODEL-MUTANT-ID])
- [ ] Generate the Osprey tdbin codec and the Osprey types from the `typediagram` CLI once [typeDiagram#96](https://github.com/Nimblesite/typeDiagram/issues/96) ships; program plugins then speak tdbin ([PROTOCOL-FRAMING])

## Phase 2: a walking skeleton, slow and correct

The smallest thing that gives a true verdict: one worker, the `command` runner, a generator that reads mutants from a file. Running end to end; process kills go through `mutantkit-exec` until Phase 0 ships.

- [ ] Windows: an agent running on Windows makes `make _ci` pass there, then CI gains a Windows job ([CI-PHASES])
- [x] A path from a plugin reply or source file that is empty, absolute, non-canonical or climbs out of the root is refused ([SAFETY-INPUT]): safety.ospml (9205dfc)
- [x] A source file that is a link, to a file outside the root or a second name for one inside, is refused before it is read, by an end-to-end test per kind of link ([SAFETY-INPUT]): discover.ospml (6f3f3c1)
- [x] The workspace copy keeps every link a link and never reads through one ([SAFETY-INPUT]): workspace.ospml (090127c); `find` and `cp -P` go when an entry kind that does not follow links ships ([osprey#493](https://github.com/Nimblesite/osprey/issues/493))
- [ ] The same path check on every configuration path, with [CONFIG-FILE]
- [x] Workspace copy, splice, restore ([EXEC-WORKSPACE]): byte-exact copy that skips version control and the run folder, the mutant written only into the copy and the original put back: workspace.ospml (211ef7b)
- [x] A test that kills the engine mid-run and finds the project untouched ([SAFETY-SOURCE-UNTOUCHED]) and no process left ([SAFETY-CLEANUP]): round trip Step 10 (4071ea3)
- [x] The `command` runner with a deadline that kills the process tree ([RUNNER-COMMAND], [RUNNER-TIMEOUT]), behind the runner contract: it declares its capabilities, and each outcome maps to one status, a build failure never a kill ([RUNNER-CONTRACT], [RUNNER-CAPS], [RUNNER-OUTCOME], [RUNNER-COMMAND-EXEC]): runner_command.ospml (b26f1fb)
- [x] Discover and hash the files in scope; a generator reply read from a file, refused whole when it names a file it was not sent ([EXEC-PIPELINE], [MODEL-SOURCE-FILE], [SAFETY-INPUT]): discover.ospml (0614e80)
- [x] Baseline, and a red baseline stopping the run ([EXEC-PIPELINE]): run.ospml (b26f1fb)
- [x] Statuses and score ([SCORE-DEFINITION], [SCORE-INVALID], [SCORE-HONEST]), and each runner outcome to one status ([RUNNER-OUTCOME]): `@mutantkit/engine` score.ospml (1c2a2ca)
- [x] A mutant is applied by byte span only when its `original` is there, else `RuntimeError` ([MODEL-MUTANT], [EXEC-WORKSPACE]): splice.ospml (1c2a2ca)
- [x] Exit codes from the score, the threshold and honesty ([CLI-EXIT]): exit_code.ospml (9205dfc)
- [x] `mutantkit list` from arguments, proved in CI on a real generator's reply ([CLI-COMMANDS], [CLI-EXIT]): cli.ospml (c6be9d4)
- [x] The `events` reporter writes the run folder; `mutantkit report` rebuilds the elements and terminal reports from it ([REPORT-EVENTS], [REPORT-FORMATS]): run_folder.ospml (0ffe3bc)
- [x] `mutantkit run` ([CLI-COMMANDS]): run.ospml, run_args.ospml (b26f1fb, 15c41b1)
- [ ] `mutantkit.toml` replaces the arguments once a TOML decoder ships ([osprey#774](https://github.com/Nimblesite/osprey/issues/774), [CONFIG-FILE])
- [x] The `elements-json` reporter over the event stream ([REPORT-ELEMENTS], [REPORT-EVENTS]); its output checked by hand against the published schema with `check-jsonschema` (620b3ec)
- [x] The `terminal` reporter: survivors first, covered and default operators before others, every untrusted text escaped ([REPORT-SURVIVOR], [SAFETY-INPUT]): report_terminal.ospml (afc61f7)
- [x] CI validates the elements JSON against a pinned copy of the published schema ([REPORT-ELEMENTS]) (dddd98c); survivors list the nearby mutants their tests killed ([REPORT-SURVIVOR]) (673934c)
- [ ] Proofs of splice, score and lifecycle in Osprey's proof kernel, with a floor file that only goes up ([PROOF-ENGINE]). Waits for [osprey#775](https://github.com/Nimblesite/osprey/issues/775): no theorem can name a package's functions yet
- [x] The first end-to-end fixture: a project tested by a plain shell command, with a known set of survivors ([CONFORM-SUITE]): `tests/fixtures/conform/python` (36ed5eb); `mutantkit run` reports exactly its survivors in CI (15c41b1)

## Phase 3: generators on first-party parsers [GENERATOR-PARSER]

- [x] The shared generator library: contract and framing, mutant ids, `core/` operator tables, suppression comments, the span check and the input checks, lifted out of `generator-osprey` so a generator is a parser binding and a walk ([GENERATOR-SHARED]) (431b400, 375ae10)
- [x] The `python` example generator (Phase R) ([GENERATOR-EXAMPLES]) (ede2f27, 375ae10)
- [ ] One example generator over a first-party C interface, in process (rank 1, blocked on [osprey#795](https://github.com/Nimblesite/osprey/issues/795), [#796](https://github.com/Nimblesite/osprey/issues/796), [#798](https://github.com/Nimblesite/osprey/issues/798)): candidates Prism for Ruby and libclang for C, dynamically loaded from the project's toolchain rather than bundled; its spec declaring its rank, corpus, conformance run and a fixture project with known survivors ([GENERATOR-PARSER], [GENERATOR-EXAMPLES], [CONFORM-SUITE])
- [x] Generator conformance reports, per generator, the share of default mutants that did not compile; enforces per-generator rank specs, build-before-test for untyped generators, Rank 3 corpus-compile proof, and Rank 4 written-reason checks ([GENERATOR-PARSER], [GENERATOR-CONTRACT], [OPERATOR-DEFAULT-SET]) (2593eca)
- [ ] `mutantkit.suppress.toml` (suppress by mutant id with mandatory reason, error on unmatched suppression) and equivalence-rule soundness corpus checks in generator conformance ([FILTER-SUPPRESS], [FILTER-ARID], [FILTER-EQUIV-RULES])

## Phase 4: fast [SCHED-SELECT]

- [x] `--jobs N` workers on fibers ([EXEC-WORKERS]): workers.ospml, run_args.ospml (44cd172)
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

- [x] `html` reporter (`mutation-report.html`, self-contained offline file with MutantKit tokens, both scores, counts, survivors first, per-file totals, and source lines with every mutant at its line; rebuilt by `mutantkit report` from `events.jsonl`) ([REPORT-FORMATS], [REPORT-HTML], [REPORT-EVENTS]): `report_html.ospml` (0a0e943, f547dd0)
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

The generator lives here until the Osprey repository ships its own type-aware one; the rest is done in the Osprey repository.

- [x] Osprey AST generator program plugin (`mutantkit-ospreyast`, now in Osprey under `src/osprey/packages/generator-osprey`) over in-process `@mutantkit/parser-osprey-ml` CST for `osprey-ml` and `osprey --ast-json` for default `.osp`, verifying exact byte spans, with an Osprey conformance fixture proved by the oracle and `mutantkit run` (`tests/fixtures/conform/osprey`) ([GENERATOR-OSPREY], [CONFORM-SUITE]) (06829a1, 475f575, 84e56c8)
- [x] Standalone zero-dependency tree-sitter-style Osprey ML CST parser (`src/osprey/packages/parser-osprey-ml`, `@mutantkit/parser-osprey-ml`): flat-arena zero-copy CST, named fields, `TreeCursor`, declarative query engine, error recovery, O(N) byte-list lexer/Pratt parser, Lean-proved invariants (`proofs/MutantKit.lean`), wired in process into `generator-osprey` for `osprey-ml` ([GENERATOR-OSPREY], [PROOF-ENGINE])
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

From [engine-review-leads.md](engine-review-leads.md), ranked. Each is reproduced by a failing end-to-end test, then fixed; a lead that does not reproduce is deleted with the reason.

- [x] 5. A Timeout reached beside other mutants is judged again alone ([EXEC-LOAD]) (6acd5e0)
- [x] 12. A link planted in the copy by a build or test makes the engine write the mutant into the user's tree ([SAFETY-SOURCE-UNTOUCHED]) (c14e7cc)
- [x] 1. No limit on the share of mutants left out as CompileError: a run with most of them excluded passes ([SCORE-HONEST]) (a2e9916)
- [ ] 2. `--build` is taken on trust: a build step that compiles nothing leaves false kills ([RUNNER-OUTCOME])
- [x] 3. The build deadline comes from one warm build; each extra worker's first build is cold ([EXEC-LOAD], side-by-side baseline) (3134f27)
- [x] 4, 8. File times in the copy: a same-second, same-size mutant is invisible to a cache keyed on time and size; the copy makes stale artifacts look fresh ([EXEC-WORKSPACE]) (008a6d2)
- [x] 6, 7. What a build or test leaves in the copy is never reset, and the copy is never checked against discovery again ([EXEC-WORKSPACE]) (406bff2)
- [x] 10. The helper kills the process group, not the tree: a child in a new session survives and can hang the engine ([SAFETY-CLEANUP], [RUNNER-COMMAND-EXEC]) (6976f64)
- [x] 11. A test process killed by a signal the mutant caused is a RuntimeError, not a kill ([RUNNER-OUTCOME]) (8edc7e7)
- [x] 13. The same edit under two ids, or in both lists, runs and counts twice ([MODEL-MUTANT-ID]) (a35e77e)
- [x] 14. A killed engine leaves `workspace/` behind; a failed removal is swallowed ([SAFETY-CLEANUP]) (fd80490)
- [x] 15. A file name in another Unicode normal form refuses the whole reply ([SAFETY-INPUT]) (fd80490)
- [ ] 16. Speed: the events file is rewritten for every event (osprey#778), copies are made one after another, no test selection ([SCHED-SELECT])

Toolchain review leads (`v0.3.0` release review):

- [ ] T1. `mutantkit-exec` on Windows: `cmd.spawn()` runs before `AssignProcessToJobObject` (`CREATE_SUSPENDED` race), `Instant::now() + Duration::from_millis(u64::MAX)` can overflow QPC after spawn, no `SetConsoleCtrlHandler`, and `open_parent()` uses `CreateToolhelp32Snapshot` after startup ([RUNNER-COMMAND-EXEC], [SAFETY-CLEANUP]) — Windows-only (round-2 L-new-4); cannot reproduce on macOS, verify and fix on a Windows runner
- [x] T2. `mutantkit-exec` `--stdin` followed symlinks instead of refusing them like `--status`/`--stdout`/`--stderr` ([SAFETY-INPUT]) (5c621f2)
- [x] T5. `packs/dart/queries/enclosing.scm` omitted `member_declaration`, so editing a sibling method in a class shifted constructor mutant IDs ([MODEL-MUTANT-ID]) (5c621f2)
- [x] T6 (round-2 L-new-1). `mutantkit-exec` left an empty newly created `--stdout` file behind when `--stderr` or `--stdin` setup failed ([SAFETY-CLEANUP]) — fixed by opening `--stdin` before output files and removing `--stdout` if `--stderr` fails (c4efe33)
- [ ] T7 (round-2 L-new-3). Model `stampUnchanged` (size + sub-second mtime fast path guarding whole-second stamps with `isCoarse`) explicitly in `proofs/MutantKit.lean` alongside `copyClean`'s full-hash assumption ([PROOF-ENGINE], [EXEC-WORKSPACE])
- ~~T3. `mutantkit-exec` Unix `tracked` PID set never removes exited PIDs during a run~~ — deleted: retaining exited intermediate PIDs in `tracked` is intentional so `setsid()` grandchildren still match `tracked.contains(&pgid)` after their session leader exits, and PID wraparound does not reproduce within a single mutant deadline.
- ~~T4. `mutantkit-ospreyast` does not run `osprey --check` per mutant (e.g. `"hi" + a` -> `"hi" - a`)~~ — deleted: type-dependent non-compiling mutants are intentionally caught by the required `--build` stage as `CompileError` ([RUNNER-OUTCOME]) rather than duplicating full compilation inside the interim generator; type-aware filtering belongs in the Osprey-repo generator ([GENERATOR-OSPREY]).
- ~~T8 (round-2 L-new-2). `packs/dart/queries/exclude_boolean_const.scm` does not exclude booleans nested inside `const` constructor elements (`const s = {C(true), C(false)};`) or non-local `const bool` aliases in const map keys~~ — deleted: whether `{C(true), C(false)}` or a named `const bool` alias triggers `EQUAL_ELEMENTS_IN_CONST_SET` depends on const-evaluation and non-local types; excluding all booleans nested inside set/map literals would suppress live mutants in non-const sets and map values, and `--build` already reports genuine const-set collisions cleanly as `CompileError` ([RUNNER-OUTCOME]).

Engine review leads (`v0.3.0` release review):

- [x] L1. Concurrent `events.jsonl` truncation race against `discoveredFilesOf` ([EXEC-WORKSPACE]) — fixed by carrying discovered `TrackedFile` metadata in memory in `RunContext` and deleting `discoveredFilesOf` (24fa411)
- [x] L4. `seedSlots` incremented `inFlight` even on empty job lists ([EXEC-WORKERS]) — fixed by unifying seeding and refill through `dispatchNext` with `Channel (atLeastOne used)` (24fa411)
- [ ] L5 (round-2 NL4). `writeWithFreshMtime` advances file mtimes monotonically (+2 s per mutant) until [osprey#782](https://github.com/Nimblesite/osprey/issues/782) provides sub-second `setFileMtime`; long runs on one file can push mtimes minutes ahead of wall clock ([EXEC-WORKSPACE], [DEPEND-OSPREY])
- [ ] NL2. `sourceDrift` skips SHA-256 when `(size, ns-mtime)` matches and is non-coarse (`!isCoarse`), so a build/test that rewrites a discovered source file while forging both exact byte size and nanosecond mtime (`touch -r`) bypasses fast-path drift detection; tracked alongside T7 to model `stampUnchanged` explicitly in `proofs/MutantKit.lean` ([EXEC-WORKSPACE], [PROOF-ENGINE])
- [ ] NL3. `runList` keys its temporary scratch directory on `monotonicMillis ()` (so two concurrent `mutantkit list` runs on the same root in the same millisecond can collide on `makeDirExclusive`) and discards `cleanDir scratch`'s error ([SAFETY-CLEANUP], [CLI-COMMANDS])
- ~~L2. Lean `percent` models `Nat` division instead of `toFloat` / `floor(v * 10.0) / 10.0`~~ — deleted: exhaustive check over `1 <= den <= 2000` found zero display discrepancies, and `percentText` truncates downward so reported scores never exceed the true ratio ([SCORE-DEFINITION]).
- ~~L3. `mutantkit report` does not deduplicate `MutantFinished` events~~ — deleted: engine runs flush each mutant index once and refuse existing run folders, so valid event streams cannot contain duplicate `MutantFinished` records ([REPORT-EVENTS]).
- ~~NL1. `mutantBudget` 1-week (604,800,000 ms) cap vs `deadlineFor` theoretical max (`8.64e10` ms) and outer `budget + 60 s` fiber timeout~~ — deleted: a 7-day single-mutant deadline does not reproduce in practice, and `mutantkit-exec` enforces its own per-command deadline and kills the child process tree so `runArgv` does not block >60 s past `budget` ([EXEC-WORKERS], [RUNNER-COMMAND-EXEC]).

