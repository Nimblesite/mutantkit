# Port audit: `dart_mutant` → MutantKit

Verified audit of the `dart_mutant` checkout (`2ceb58e`, read-only) against MutantKit (`factory-engine` at `a2e9916`), plus every formula cited in [the research](../specs/research.md) that the engine implements or must implement ([MIGRATE-DART-MUTANT]). Nothing is marked **Has** unless directly verified in both codebases.

dart_mutant is a starting point, not the exemplar ([MIGRATE-DART-MUTANT]): this audit exists so its users lose nothing, not to copy its design. The former tree-sitter generator (`mutantkit-treesitter`) and `packs/dart` have been deleted (`ce57dfc`); Dart parsing, operators and fixtures belong in `dart_mutant` on the Dart SDK's analyzer ([GENERATOR-PARSER], [GENERATOR-EXAMPLES]).

Status legend:
- **Has**: implemented and verified in MutantKit.
- **Differs**: intentionally different in MutantKit, with the reason and spec ID.
- **Lacks**: not yet implemented in MutantKit (linked to its phase in [framework.md](framework.md)).

---

## 1. CLI flags (`dart_mutant/src/cli/mod.rs` and `src/main.rs`)

| `dart_mutant` flag | Default / active in `dart_mutant`? | MutantKit status | Details / reason |
| --- | --- | --- | --- |
| `--version` / `-V`, `--version --json` | Active (`main.rs` deploy-toolkit manifest) | **Lacks** | Engine CLI (`cli.ospml`) has no `--version` or `--version --json` contract yet; Phase 6 ([MIGRATE-DART-MUTANT]). |
| `--path` / `-p <dir>` | `.` (active) | **Differs** | Positional `<project-root>` in `mutantkit list` and `mutantkit run` until `mutantkit.toml` / presets land ([CONFIG-FILE], [CONFIG-PRESET]). |
| `--glob` / `-g <pattern>` | `lib/**/*.dart` (**parsed, unused** in `main.rs`) | **Has (CLI)** | Repeatable `--source <path-or-glob>` on `mutantkit list` and `mutantkit run` ([SCOPE-FILES]); `mutantkit.toml` defaults are Phase 4 ([CONFIG-FILE]). |
| `--exclude` / `-e <glob>...` | `**/*.g.dart`, `**/*.freezed.dart`, `**/*.mocks.dart`, `**/generated/**`, `**/test/**`, `**/*_test.dart` (active) | **Has (CLI)** | Repeatable `--exclude <path-or-glob>` on `mutantkit list` and `mutantkit run` ([SCOPE-FILES]); VCS folders are always pruned, while `mutantkit.toml` and generated-file defaults are Phase 4. |
| `--parallel` / `-j <n>` | `num_cpus()` (active) | **Differs** | `--jobs <n>`, defaults to `max(1, hostCores / 2)` because runners are themselves parallel ([EXEC-WORKERS]), and halves workers automatically when side-by-side baseline fails ([EXEC-LOAD]). |
| `--timeout` / `-t <secs>` | `30` s fixed per mutant (active) | **Differs** | Baseline-derived PIT formula (`--deadline-factor` default `150%`, `--deadline-slack` default `5000` ms) plus `--baseline-deadline` (default `600000` ms), with load re-verification alone ([RUNNER-TIMEOUT], [EXEC-LOAD]). |
| `--threshold <f64>` | `0.0` (active; exit 1 below) | **Has** | `--threshold <percent>` on `mutantkit run` and `mutantkit report` (exit 0 at/above, 1 below or `n/a`, 2 if dishonest) ([SCORE-THRESHOLD], [CLI-EXIT]). |
| `--output` / `-o <dir>` | `./mutation-reports` (active; overwrites) | **Differs** | Positional `<new-run-folder>`, required to be new and outside `<project-root>` by canonical path so the user's tree and old runs are never overwritten ([SAFETY-SOURCE-UNTOUCHED]). |
| `--dry-run` | `false` (active; prints up to 10 mutants) | **Differs** | Separate command `mutantkit list` prints every mutant and skip reason with total/to-run summary ([CLI-COMMANDS]). |
| `--quiet` / `-q`, `--verbose` / `-v` | `false` (active; tracing stderr filter) | **Lacks** | Engine has no verbosity flags or structured progress logging yet (Phase 5). |
| `--test-command <cmd>` | `dart test` (**parsed, unused**; `runner/mod.rs` hardcodes `dart test --reporter=compact`) | **Differs** | Requires explicit `--build <argv>... --test <argv>...` (no shell unless explicit) so compile errors are never counted as kills ([RUNNER-COMMAND], [RUNNER-OUTCOME]). |
| `--sample <n>` | `None` (active; unseeded `thread_rng().shuffle` + truncate) | **Lacks** | Planned as seeded, file-stratified `--sample N|P%` with `--seed` and confidence interval in Phase 4 ([SCHED-SAMPLE]). |
| `--operators <list>` | `None` (**parsed, unused** in `main.rs`) | **Differs** | Supported in the generator protocol (`GenerateJob.operatorIds`) and `@mutantkit/generator-shared` (`inDefaultSet` when empty), not yet exposed as an engine CLI flag (Phase 4/5, [OPERATOR-DEFAULT-SET]). |
| `--coverage-file <path>` | `None` (**parsed, unused**) | **Lacks** | Per-test coverage and `NoCoverage` from runner baseline are Phase 4 ([MODEL-COVERAGE], [RUNNER-CAP-PERTEST], [SCHED-SELECT]). |
| `--incremental`, `--cache-file`, `--base-ref` | `false`, `.dart_mutant_cache`, `main` (**parsed, unused**) | **Lacks** | Verdict cache (`--no-cache`, [INCR-CACHE]) and diff scope (`--since <ref>`, [SCOPE-DIFF]) are Phase 4. |
| `--ai <none\|anthropic\|openai\|ollama>`, `--ai-key`, `--ollama-model`, `--ollama-url`, `--ai-max-per-file` | Active in `main.rs` + `ai/mod.rs` | **Differs / Lacks** | Model never runs in the engine; becomes a separate `Learned` generator program plugin with full replay record in Phase 5 ([GENERATOR-LEARNED], [GOALS-NON]). |
| `--html` | `true` (active; Toxic Lab HTML) | **Has** | `report_html.ospml` writes offline `mutation-report.html` on `mutantkit run` and rebuilds it on `mutantkit report` ([REPORT-HTML]). |
| `--json` | `false` (active; Stryker schema v1) | **Differs** | Always written to `<run-folder>/mutation-report.json` as `mutation-testing-elements` schema **v2**, validated against the pinned JSON schema in CI ([REPORT-ELEMENTS]). |
| `--junit` | `false` (**parsed, unused**) | **Lacks** | `junit` reporter is Phase 5 ([REPORT-FORMATS]). |
| `--ai-report` | `false` (active; `mutation-report-ai.md`) | **Lacks** | `markdown` survivor-task reporter (`mutantkit run --mutant <id>`) is Phase 5 ([REPORT-AGENT], [REPORT-FORMATS]). |
| `--open` | `false` (**parsed, unused**) | **Differs** | Not ported; opening browsers violates unattended CI/agent safety. |

---

## 2. Behaviours (`runner`, `mutation`, `parser`, `report`)

### Runner (`dart_mutant/src/runner/mod.rs`)

| `dart_mutant` behaviour | MutantKit status | Details / reason |
| --- | --- | --- |
| Mutates files **in place** with RAII `FileRestoreGuard` and per-file `Mutex` | **Differs** | Each worker owns a full workspace copy under `<run-folder>/workspace/worker-N`; the user's tree is opened read-only and never written ([SAFETY-SOURCE-UNTOUCHED], [EXEC-WORKSPACE]). Links planted in the copy are refused before read/restore (`c14e7cc`). |
| Pre-flight baseline check (`verify_baseline`) aborts on red baseline | **Has** | `baselineRefusal` stops on failing tests, build error, baseline timeout, or crash; side-by-side baseline verifies concurrency ([EXEC-PIPELINE], [EXEC-LOAD]). |
| Hardcoded `dart test --reporter=compact` | **Differs / Lacks** | Engine has generic `command` runner (`runner_command.ospml`); linked `dart-test` and `flutter-test` runners with per-test coverage/selection are Phase 4 ([RUNNER-SHIPPED]). |
| Any non-zero exit of `dart test` counts as `Killed` (compile errors become kills) | **Differs** | Build step is mandatory in `command` runner; build failures become `CompileError`, never `Killed` ([RUNNER-OUTCOME], [SCORE-HONEST]). |
| Fixed `tokio::time::timeout` drops child future (does not guarantee process-tree kill) | **Differs** | Runs commands directly via Osprey `0.49.0`'s non-shell `spawnArgv` with explicit file/`null` stdio, killing reachable and new-session descendants at the deadline and on parent death (`596477b`; remaining edge cases tracked in `osprey#818`) ([RUNNER-COMMAND-EXEC], [SAFETY-CLEANUP]). |
| Parallel timeout accepted immediately as `Timeout` (detected) | **Differs** | Any slow-shaped verdict (`Timeout`, build past deadline, `RuntimeError`) reached beside other mutants is held back and re-judged alone under fresh unloaded deadlines ([EXEC-LOAD]). |
| Parallelism via `tokio::Semaphore(parallel_jobs)` + `AtomicUsize` progress bar | **Differs** | Osprey fiber worker pool (`workers.ospml`) with deterministic in-order event flushing and worker retirement after 2 consecutive runner crashes ([EXEC-WORKERS]). No live progress bar yet (Phase 5). |
| `Error` status on file read/write/spawn failure, no honesty gate | **Differs** | Mapped to `RuntimeError`; >1% `RuntimeError` or >25% `CompileError` (configurable `--max-compile-error` on `report`) fails the run with exit 2 ([SCORE-HONEST]). |

### Mutation model and generation (`dart_mutant/src/mutation/mod.rs`, `parser/mod.rs`, `mutators/mod.rs`)

| `dart_mutant` behaviour | MutantKit status | Details / reason |
| --- | --- | --- |
| MD5 mutant ID over `file:line:original:replacement` (changes when lines shift) | **Differs** | First 16 hex chars of SHA-256 over length-prefixed `(file, operatorId, original, replacement, normalizedEnclosingDecl, occurrenceIndex)` — line-independent ([MODEL-MUTANT-ID]). Duplicate IDs/edits refused (`a35e77e`). |
| `Mutation::apply` silently returns unmodified source on out-of-bounds byte span, does not check `original` | **Differs** | `splice.ospml` verifies `spanFits` and exact `found == mutant.original`; mismatch yields `RuntimeError`, never a silent skip or wrong edit ([MODEL-MUTANT]). |
| Discovery prunes hidden dirs (`.dart_tool`, `.git`, `.fvm`), `build`, `node_modules`, skips symlinks, skips `.g.dart`/`.freezed.dart`/`.mocks.dart` | **Differs / Lacks** | Engine prunes what [EXEC-WORKSPACE] lists (version-control folders, `.lake`, `node_modules`, `.venv`, `__pycache__`, but not `build`) and refuses symlinked source files before reading ([SAFETY-INPUT]). Hidden-dir pruning and Dart generated-file excludes are not yet in engine discovery (Phase 4, [SCOPE-FILES]). |
| Tree-sitter Dart operators: arithmetic (`+ - * / %`, `~/`), comparison (`< <= > >= == !=`), logical (`&& \|\|`, `!x`), boolean (`true`/`false`), unary (`++`/`--`), null safety (`??`, `?.`, `?[]`, `!`, `??=`), compound assignment (`+= -= *= /= %=`), strings (`''` ↔ `'mutated'`), collection (`isEmpty`/`isNotEmpty`, `first`/`last`), `if` condition force/negate, statement-level void call removal (`call.remove`) | **Differs / Phase 6 (`dart_mutant`)** | Former `mutantkit-treesitter` and `packs/dart` were deleted (`ce57dfc`). Dart parsing and operators belong in `dart_mutant` on the Dart SDK's `analyzer` (rank 2a, [GENERATOR-PARSER], [GENERATOR-EXAMPLES]), applying default operators only where Dart's types allow it ([OPERATOR-DEFAULT-SET]). |
| Skips `import`/`export`/`part`/`part of` directive strings | **Differs / Phase 6 (`dart_mutant`)** | Belongs in `dart_mutant`'s analyzer-based Dart generator as an arid rule ([FILTER-ARID], [MIGRATE-DART-MUTANT]); nothing in MutantKit parses Dart. |
| `sample_mutations`: unseeded `thread_rng().shuffle` + truncate | **Lacks** | Phase 4 ([SCHED-SAMPLE]). |
| `MutantStatus`: `Killed`, `Survived`, `Timeout`, `NoCoverage`, `Error`, `Pending` | **Differs** | 7 `mutation-testing-elements` statuses: `Killed`, `Survived`, `NoCoverage`, `Timeout`, `CompileError`, `RuntimeError`, `Ignored(SkipReason)` ([MODEL-STATUS], [MODEL-SKIP]). |

### Reports (`dart_mutant/src/report/mod.rs`, `src/report/css.rs`, `src/main.rs`)

| `dart_mutant` behaviour | MutantKit status | Details / reason |
| --- | --- | --- |
| Terminal summary with color banner, score bar, counts, elapsed time | **Differs** | `report_terminal.ospml` leads with actionable survivors (covered/default first, up to 3 nearby kills by the same tests, all untrusted text escaped), then counts, mutation + covered score (rounded down to 1 decimal), honesty and incompleteness lines ([REPORT-SURVIVOR], [SAFETY-INPUT]). |
| Stryker JSON schema v1 (`schemaVersion: "1"`, `mutationScore`, `Error` mapped to `CompileError`, no `source`, no `statusReason`, no `killedBy`/`coveredBy`) | **Differs** | `report_elements.ospml` emits schema **v2** with `source` (plain canonical files only), `statusReason`, `killedBy`, `coveredBy`, `duration`, `framework`, and `config` (`generators`, `runner`), rebuilt from `events.jsonl` via `mutantkit report` ([REPORT-ELEMENTS], [REPORT-EVENTS]). |
| Score formula in `MutationResult::from_results`: `valid = total - errors - no_coverage` (excludes `NoCoverage` from main score; returns `0.0` when `valid == 0`) | **Differs** | `score.ospml` reports **both**: `mutationScore = detected / (detected + survived + noCoverage)` (uncovered mutants lower the score) and `coveredScore = detected / (detected + survived)`, both `None` (`n/a`) when denominator is 0 ([SCORE-DEFINITION]). |
| HTML report (`mutation-report.html`, Toxic Lab CSS, hide-killed filter, per-file cards) | **Has** | `report_html.ospml` writes offline self-contained `mutation-report.html` using MutantKit design tokens (`docs/design/mutantkit.css`), theme switch, survivor filter, per-file totals and source annotations, rebuilt from `events.jsonl` ([REPORT-HTML]). |
| AI markdown report (`mutation-report-ai.md` with per-file survivor counts, operator-specific test hints, `file:line` quick reference) | **Lacks** | Phase 5 (`markdown` reporter with survivor tasks and `mutantkit run --mutant <id>`, [REPORT-AGENT]). |
| Event log (`events.jsonl`) and offline rebuild (`mutantkit report`) | **Has (MutantKit addition)** | `run_folder.ospml` + `cli.ospml` ([REPORT-EVENTS]). |

---

## 3. Fixtures (`dart_mutant/tests/fixtures/`)

| `dart_mutant` fixture | What it tests | MutantKit status | Where / what is left |
| --- | --- | --- | --- |
| `simple_dart_project` (`calculator.dart`, `string_utils.dart`, `null_safe.dart` + tests) | End-to-end Dart mutation run, report generation, operator coverage | **Differs / Phase 6 (`dart_mutant`)** | Former `packs/dart/conformance/` was deleted (`ce57dfc`); Dart generator fixtures and oracle-verified Dart E2E runs belong in `dart_mutant` (Phase 6, [MIGRATE-DART-MUTANT], [CONFORM-SUITE]). |
| `sample_project` (`calculator.dart`, `string_utils.dart`, `null_safe.dart`, `null_safety_examples.dart` + tests) | Larger Dart fixture with 40+ unit tests and null-safety suite | **Lacks / Phase 6 (`dart_mutant`)** | Same as above; Phase 6 ([MIGRATE-DART-MUTANT]). |
| `red_baseline_project` (`calculator.dart` + intentionally failing `calculator_test.dart`) | Red baseline must abort rather than report 100% kills | **Has (generic)** / **Lacks (Dart fixture)** | Generic engine E2E tests `testRedBaseline` (`run_e2e.ospml`) cover failing tests, failing build, timeouts and crashes; Dart preset fixture is Phase 6. |
| `compile_error_project` (`type_sensitive.dart` + tests: `String +`, `List +`, `int /`, `int ==`→`&&`, non-null return, `final` field) | Type-incompatible mutations must fail compilation, not become kills | **Has (generic)** / **Differs / Phase 6 (`dart_mutant`)** | Engine E2E tests verify `CompileError` is never a kill (`run_e2e.ospml`). Former `mutantkit-treesitter`'s `dart_compile_e2e.rs` was deleted (`ce57dfc`); `dart_mutant`'s analyzer-based Dart generator will avoid type-incompatible edits upfront and prove `compile_error_project` in Phase 6 ([GENERATOR-PARSER]). |
| `void_calls_project` (`side_effects.dart`: `other.validate()`, `other.persist()`, `notify()`, `await other.drain()`, braceless `if (flag) other.skip();`) | Statement-level void call removal while excluding braceless `if` body | **Differs / Phase 6 (`dart_mutant`)** | Former `packs/dart` queries were deleted (`ce57dfc`); `core/call.remove` for Dart belongs in `dart_mutant`'s analyzer-based generator and is verified against `void_calls_project` in Phase 6 ([MIGRATE-DART-MUTANT]). |

---

## 4. Cited research formulas the engine implements or must implement

Every quantitative rule in [research.md](../specs/research.md) and [framework.md](../specs/framework.md), its current implementation state, and whether it is proved in [MutantKit.lean](../../proofs/MutantKit.lean) ([PROOF-ENGINE]).

| Formula / rule | Research key | Spec ID | Definition | Engine status | Lean proof |
| --- | --- | --- | --- | --- | --- |
| **Strong mutation score & covered score** | [DeMillo1978], [Jia2011], [Papadakis2019] | [SCORE-DEFINITION], [SCORE-INVALID] | `detected = killed + timeout`; `mutationScore = 100 * detected / (detected + survived + noCoverage)` (`None` if 0); `coveredScore = 100 * detected / (detected + survived)` (`None` if 0); `CompileError`, `RuntimeError`, `Ignored` excluded from numerator and denominator. Terminal prints floor to 1 decimal (`floor(v * 10) / 10`). | **Has** (`score.ospml`, `report_terminal.ospml`) | **Proved** (`statuses_partition`, `mutationScore_le_100`, `coveredScore_le_100`, `uncounted_moves_no_score`, `nothing_detected_scores_zero`) |
| **Invalid-mutant honesty gates** | [Papadakis2019] | [SCORE-HONEST] | Run fails (exit 2) if `runtimeErrors * 100 > total` (>1%) or `compileErrors * 100 > maxCompileErrorPercent * (total - ignored)` (default 25%, configurable via `--max-compile-error`). | **Has** (`score.ospml`, `exit_code.ospml`, `report_terminal.ospml`, `run_args.ospml`, `cli.ospml`). | **Proved** (`no_errors_is_honest`, `all_compile_error_is_dishonest`, `ignored_never_hides_compile_errors`) |
| **PIT baseline-derived deadline** | [Coles2016] | [RUNNER-TIMEOUT] | PIT's `baseline * factor + constant` (PIT default `1.25x + 4 s`; MutantKit default `1.50x + 5 s`, integer ceiling `max(1, floor((baseline * factorPercent + 99) / 100) + slackMillis)`). | **Has** (`runner_command.ospml`); **gap**: whole-suite baseline only until per-test selection lands, and factor/slack floor not yet enforced against 1 ms foot-gun (lead 5/1.10). | **Proved** (`deadline_pos`, `deadline_ge_baseline`, `deadline_mono`, `deadline_never_wraps`) |
| **Load-invariant concurrency & halving** | [Coles2016] | [EXEC-LOAD], [EXEC-WORKERS] | Side-by-side unmutated baseline halves workers `N -> N/2 -> ... -> 1` until all copies pass; loaded deadlines use `max` across active copies; any slow-shaped verdict reached beside others is held back and judged alone under `max(first, alone)`. | **Has** (`alone.ospml`, `workers.ospml`) | **Proved** (`slow_verdict_beside_is_never_recorded`, `kill_and_survival_stand`, `alone_deadline_never_shorter`, `proveCount_pos`, `proveCount_le`, `proveCount_safe_or_one`, `maxLoaded_ge_mem`, `loaded_deadline_ge_every`) |
| **Threshold & monotonic ratchet** | [Chekam2017] | [SCORE-THRESHOLD] | Pass iff `mutationScore >= threshold`; ratchet compares against stored floor `r` and updates `r' = max(r, mutationScore)`. | **Partial**: `--threshold` implemented (`exit_code.ospml`); `--ratchet <file>` **Lacks** (Phase 5). | **Lacks** (add exit-code / ratchet monotonicity theorem when `--ratchet` lands) |
| **Stratified random sampling & interval** | [Gopinath2016] | [SCHED-SAMPLE] | Seeded (`--seed`) random sample (`--sample N` or `P%`), stratified proportionally by file; report score confidence interval (Wilson / finite-population-corrected interval for sample size `n` from population `N`). | **Lacks** (Phase 4; `SkipReason::Sampled(Seed)` is in model and reporters). | **Lacks** |
| **Per-test coverage selection & kill-first ordering** | [Zhang2013], [Coles2016] | [SCHED-SELECT], [SCHED-ORDER] | Select `T(m) = { t in T : line(m) in cov(t) }`; empty `T(m)` -> `NoCoverage` without running; order `T(m)` by neighbouring kill history first, then ascending `baselineMillis`; stop at first failure. | **Lacks** (Phase 4; `Coverage`/`LineCoverage` in model). | **Lacks** |
| **One mutant per line by operator priority** | [Petrovic2018], [Petrovic2022] | [SCHED-PER-LINE] | Keep at most 1 mutant per source line under a deterministic operator priority; default for `--since <ref>` diff-scoped runs. | **Lacks** (Phase 4). | **Lacks** |
| **Trivial Compiler Equivalence (TCE)** | [Papadakis2015] | [EQUIV-TCE] | Compare optimized artifact hash `H(P_m)` against `H(P_0)` (equivalent -> `Ignored(Equivalent(None))`) and against earlier mutants `H(P_k)` (duplicate -> `Ignored(Equivalent(Some(k)))`, reuse verdict). | **Lacks** (Phase 4; `artifactHash` and `Twin` in model). | **Lacks** |
| **Dynamic subsumption & minimal mutant score** | [Ammann2014], [Papadakis2019] | [SCORE-SUBSUMED] | Under `--matrix`, collect full kill set `K(m)` for every mutant; `m1` subsumes `m2` iff `K(m1)` is non-empty and `K(m1) <= K(m2)`; report score over minimal non-subsumed representatives `M_min`. | **Lacks** (Later). | **Lacks** |
| **Actionable survivor ranking** | [Kaufman2022], [Schuler2013], [Hu2026], [Shu2026] | [REPORT-SURVIVOR], [EQUIV-ADVICE] | Order survivors covered before uncovered, default operators before non-default, with up to 3 nearest same-file kills by the same passing tests; future ranking by coverage change / equivalence advice (never altering verdicts, [Tandon2026]). | **Has** (tier rank + nearby kills in `report_terminal.ospml`); advice/coverage-change signals **Lacks** (Phase 5 / Later). | **Lacks** |
