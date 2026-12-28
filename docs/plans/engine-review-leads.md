# Engine review leads

A hostile read-only review of the engine by a second model (2026-12-19). **Leads, not facts**: each is reproduced with a failing end-to-end test before it is fixed ([SCORE-HONEST], [EXEC-LOAD], [SAFETY-SOURCE-UNTOUCHED]). The checklist is in [framework.md](framework.md).

**Pinned for this review** (the tree moved 6 commits while I worked; none of them touch the mechanisms below):
- Engine: HEAD `06829a1` (`--jobs N` + `--build` required), built to `$SCRATCH/mk-head2/mutantkit`; HEAD `408ba2a` (build optional) at `$SCRATCH/mk-head/mutantkit` for the confirmed bug.
- Helper: `src/toolchain/target/release/mutantkit-exec` (built 19:12, matches `src/toolchain/crates/mutantkit-exec/src`).
- Repros: `$SCRATCH/repro/*.py`, run as `python3 <file>.py` from `$SCRATCH/repro` (harness `h.py`). Line numbers are from `06829a1`; `workers.ospml` shifted by +4 lines in `0773c57`.

## Ranked summary

| # | Finding | Verdict effect | Sev | Repro |
|---|---|---|---|---|
| 1 | CompileError is excluded from the score with **no honesty gate**: 36/44 mutants never ran and the run passes | score computed over a biased few; exit 0 | **Critical** | `a_compile_excluded.py` |
| 2 | `--build` is a promise, not a check (`--build true`, partial builds accepted): a non-compiling mutant is still Killed | false Killed | **Critical** (the in-flight fix leaves it) | `n_partial_build.py` |
| 3 | Build deadline derived from a **no-op / idle / single baseline build**; under `--jobs N` every extra worker's first build is cold and contended | mass CompileError → excluded (see #1) | **High** | `c_build_deadline.py`, `p_parallel.py` |
| 4 | Mutant written with the current mtime: **same-second, same-size edits are invisible to mtime(size) caches** (CPython pyc) → tests run the previous mutant's bytecode | false Survived **and** false Killed | **High** | `b_stale_pyc.py`, `b2_stale_pyc_proof.py` |
| 5 | Timeout = detected, deadline from one unloaded sample, no confirmation re-run; `--deadline-factor 0 --deadline-slack 0` = 1 ms deadline | false Killed (128/129 equivalent mutants "detected") | **High** | `p2_contention.py`, `fhi_misc.py`, (R-O) |
| 6 | State a test/build leaves in the copy (persisted caches, snapshots) is never reset | false Survived (score 0%) / false Killed | High | `fhi_misc.py` |
| 7 | The copy drifts (codegen/formatter writes other files); discovery hashes are never re-checked | false Killed (100% on equivalent mutants) | High | `g_drift.py` |
| 8 | The copy resets every mtime to "now" in readdir order: stale artifacts in the user's tree look fresh → baseline green where the user's `make` is red | false Killed (100%) | Medium-High | `m_mtime.py` |
| 9 | Copied build config with absolute paths to the original tree: the build never sees the mutant | false Survived (0%) | Medium | `jk.py` |
| 10 | Helper kills the **process group**, not the tree: `setsid`/daemonised grandchildren survive; a daemon inheriting the pipes **hangs the engine with no deadline** | run hangs; [SAFETY-CLEANUP] | Medium | `d_leak.py` |
| 11 | A test process that dies by **signal** (C `assert`, SIGSEGV from the mutant) is RuntimeError; in parallel, two of them retire a worker | missing from score / run fails | Medium | `e_signal.py` (E3 variant) |
| 12 | A symlink planted in the copy by a build/test makes the engine write the mutant **into the user's tree** | [SAFETY-SOURCE-UNTOUCHED] | Medium | `l_symlink.py` |
| 13 | Duplicate mutants (same edit, two ids; or in both `mutants` and `skipped`) run twice, count twice | double count | Low-Med | `fhi_misc.py` |
| 14 | Cleanup: SIGKILL leaves `workspace/` behind; `removeTree` failure swallowed → exit 0 with the copy on disk | [SAFETY-CLEANUP] | Low-Med | `jk.py`, (Q) |
| 15 | NFC/NFD file-name mismatch refuses the whole reply | honest but total failure | Low | (U) |
| 16 | Speed: ~120 ms/mutant engine floor, O(n²) events rewrite, cold sequential copies, no selection | slow | — | `perf.py`, `t5_events.py` |

---

## 1. Paths to a false **Killed**

### 1.1 (Critical) The fix for the confirmed bug turns false kills into *silently excluded* mutants with the same exit code
**Where:** `score.ospml:35-44` (`scoreOf` counts only killed/timeout/survived/noCoverage), `score.ospml:50-51` (`scoreIsHonest` looks at `runtimeErrors` only), `exit_code.ospml:14-23` (`runExit`), `runner_command.ospml:82-90` (`afterBuild`: any build failure/timeout → `BuildFailed` → `CompileError`).

**Mechanism:** `CompileError` is in neither numerator nor denominator ([SCORE-INVALID]) — fine for a few — but nothing bounds the excluded share. Only `RuntimeError > 1%` fails a run. A broken build command, a too-tight build deadline (1.3), or a slow machine turns most mutants into `CompileError`; the score is then computed over the few that happened to build, and the run exits 0. This is exactly `dart-run2`: `7 killed, 1 survived, 36 compile error` → `87.5%` → `rc=0`.

**Repro** (`a_compile_excluded.py`): 37 mutants, a build that fails on 36 of them, `--threshold 80`:
```
exit=0
MutantKit: 37 mutants: 1 killed, 0 timeout, 0 survived, 0 no coverage, 0 undecided, 36 compile error, 0 runtime error, 0 ignored
Mutation score 100.0% (covered 100.0%)
```
All-compile-error run without a threshold: `Mutation score n/a` → `exit=0`.

**Fix:** gate on the excluded share (CompileError + RuntimeError + Timeout above e.g. 5–10% → exit 2), and on `n/a`; print the excluded share next to the score; a threshold run with `mutationScore = None` already fails only with `--threshold`.

### 1.2 (Critical) `--build` is a promise, not a check
**Where:** `run_args.ospml:95,116-118` (any `--build` accepted), `runner_command.ospml:55-58,61-65` (`exitOutcome`: any non-zero exit of the *test* command is `Failed` → `Killed`).

**Mechanism:** the engine never verifies the build step compiles what the test step compiles. `--build true` is accepted; `cargo build` does not build test targets; `go test`/`dart test`/`ctest` build on their own; `make -i` returns 0. A mutant that breaks only the test build fails the test command by a non-zero exit → Killed.

**Repro** (`n_partial_build.py`, HEAD 06829a1): `--build cc -c calc.c -o calc.o` (library only), `--test sh test.sh` where `test.sh` = `cc -o tt calc.c main.c && ./tt`; mutant renames `add` → `plus` (never compiles):
```
exit=0  MutantKit: 2 mutants: 2 killed, 0 timeout, 0 survived, ... 0 compile error ...
('rename', 'Killed', 114)
```
Same with `--build true`. dart_logging's 36 "kills" reproduce verbatim this way.

**Fix:** a **canary**: once per run, write a deliberately broken file (or an empty file) into the worker's copy and run build+test; anything other than `CompileError`/`Killed` means the pipeline does not see the copy → refuse. It also catches 2.3 (wrong file / absolute paths) and 2.1 (stale caches) for free. Document that the build must build the test targets.

### 1.3 (High) Build deadline from the wrong sample; parallel workers start cold
**Where:** `runner_command.ospml:15-16` (`deadlineFor`), `run.ospml:103` (deadlines = baseline build/test × 1.5 + 5 s), `workers.ospml:149-159` (workers 1..N-1 get **fresh, never-built** copies), `runner_command.ospml:82-90`.

**Mechanism:** the baseline build runs once, alone, in a fresh copy of the user's tree. If the tree already contains up-to-date artifacts, the baseline build is a no-op (ms) → deadline ≈ 5 s, while a real incremental build (relink, kernel compile, `pub get`) takes longer → `BuildFailed(deadline)` → `CompileError` → excluded (1.1). With `--jobs N`, the first mutant of every extra worker pays a *cold* build under that deadline, contending with N−1 other cold builds.

**Repro A** (`c_build_deadline.py`): content-keyed build cache (ccache/bazel/gradle-like), baseline build = no-op (ms), mutant builds take 6 s:
```
exit=0  MutantKit: 2 mutants: 0 killed, ..., 2 compile error ...   Mutation score n/a (covered n/a)
statusReason: 'the build command ran past its deadline of 5087 ms'
```
**Repro B** (`p_parallel.py`, HEAD, `--jobs 8`, 16 equivalent mutants, 8-way CPU-bound cold build):
```
MutantKit: 16 mutants: 0 killed, 0 timeout, 9 survived, 0 no coverage, 0 undecided, 7 compile error, ...
('eq0', 'Survived', 279) ('eq1'..'eq7', 'CompileError', 10816)   # exactly the first mutant of each cold worker
```

**Fix:** warm every worker's copy (run the build, ideally a test run) **before** dispatch, outside any mutant deadline; re-derive deadlines from the warm builds; floor the build deadline at a multiple of the *slowest* observed warm build.

### 1.4 (High) Stale build caches: same-second, same-size mutant is invisible
**Where:** `workspace.ospml:152-157` (`withEdit`: `writeFile(edit.path, edit.mutated)` gets the current mtime; restore too). Nothing forces cache invalidation.

**Mechanism:** CPython's default pyc invalidation compares `int(mtime)` and `size` of the source. Two mutants of equal byte length applied within the same second → `compileall` and `import` consider the pyc fresh → the tests run the **previous** mutant's bytecode. Any tool with 1-second granularity (HFS+, ext3, exFAT, some Docker/network volumes; make/ninja there) behaves the same. One worker runs 8–10 such mutants per second.

**Repro** (`b_stale_pyc.py`, real CPython, `--build python3 -m compileall -q lib`, `--test python3 test_calc.py`, 10 same-length mutants; only `s1/s2-commute` are equivalent):
```
MutantKit: 10 mutants: 4 killed, 0 timeout, 6 survived, ...
false survivors: 5 -> [k0..k4]      ('s2-commute', 'Killed', 182)   # an equivalent mutant, killed by k7's stale bytecode
Mutation score 40.0% (covered 40.0%)  vs. the true 80%
```
`b2_stale_pyc_proof.py` shows the pyc header (`source_mtime`, `size`) unchanged after the mutant is written and `add(2,3) = 5` from the stale pyc.

**Fix:** give each mutant a synthetic, strictly increasing mtime (e.g. `touch -t` to baseline + 2 s × index) so it is never in the same second as any artifact; or `utimensat` once Osprey can set times (same gap family as osprey#777).

### 1.5 (High) Timeout = detected, from a single unloaded sample, never confirmed
**Where:** `runner_command.ospml:61-65` (`TimedOut` → `Timeout`, counted as detected per [RUNNER-TIMEOUT]), `:15-16`, `run.ospml:103`.

**Mechanism:** a passing test that is merely slow (loaded CI, GC, network) past `1.5×baseline+5 s` becomes a kill. Parallel mode makes this systematic: the baseline is measured alone; mutants run N-wide (and `dart test` is itself parallel).

**Repro** (`p2_contention.py`, HEAD, 129 equivalent mutants, 3 s CPU-bound test, `--jobs 64` on 14 cores):
```
MutantKit: 129 mutants: 0 killed, 128 timeout, 1 survived, ...   Mutation score 99.2%
```
`fhi_misc.py` (R-I): a test that is slow (7 s) for unrelated reasons on one mutant → `('s2-equivalent', 'Timeout', 5164)` → counted. `--deadline-factor 0 --deadline-slack 0` yields a **1 ms** deadline (`atLeastOne`) and `100%` from timeouts (the test suite asserts this behaviour as intended, `run_e2e.ospml` "flat").

**Fix:** re-run a timed-out mutant once in isolation before calling it detected; measure the baseline under the same concurrency (or scale the deadline by `--jobs`); refuse factor/slack combinations that produce a deadline below a floor (e.g. max(2 s, baseline)).

### 1.6 (High) State left by previous tests/builds is never reset
**Where:** `workspace.ospml:152-157` (only the mutated file is restored; caches stay warm by design [EXEC-WORKSPACE]).

**Mechanism:** anything the baseline test writes (snapshot/golden files created on first run, persisted result caches, ports held by a leaked server, counter files) changes what later mutants see. False kills when the state makes tests fail; false survivors when a cache serves the original's results.

**Repro** (`fhi_misc.py` R-H): the test memoises results in `results.json` inside the copy; 3 killer mutants → `3 survived`, `Mutation score 0.0%`.

**Fix:** at minimum detect it: after the run, diff the copy against the discovery hashes and any file the baseline created; report "state changed during the run" and mark the run dishonest (or offer a per-mutant reset for files not in the build cache).

### 1.7 (High) The copy drifts; the hashes from discovery are never used again
**Where:** `discover.ospml:66-76` (hashes computed once), `workspace.ospml:143-157` (nothing re-verifies the copy).

**Mechanism:** build steps that write source (build_runner, protoc, openapi, formatters, `go generate`) drift the copy after the baseline; only the mutated file is ever restored.

**Repro** (`g_drift.py`, `--jobs 1`): an incremental generator whose second run emits different output; 3 equivalent mutants → `3 killed`, `Mutation score 100.0%`.

**Fix:** re-hash the mutated file's *dependencies* is too expensive generically; instead re-verify all discovered files at the end of the run (cheap) and fail or flag; and verify the mutated file's hash before each `editIn` (it already reads it).

### 1.8 (Medium-High) The copy resets mtimes: stale artifacts in the user's tree look up to date
**Where:** `workspace.ospml:41-50` (`copyFile` reads/writes bytes; mtime = copy time), `:80-86` (`copyInto` walks `listDir` in **readdir order**, verified not sorted).

**Mechanism:** in the user's tree `tt` is older than `calc.c` → `make` rebuilds → red. In the copy both get "now"; if the artifact happens to be copied after the source, the baseline build is a no-op, the baseline passes against the stale binary, and the first mutant's build pulls in the user's unbuilt change → every mutant is killed. Baseline differs from the original.

**Repro** (`m_mtime.py`): binary named so that readdir copies it after the sources:
```
== R-M: stale `tt` binary in the user's tree; the user's own `make tt && ./tt` is red ==
exit=0  MutantKit: 3 mutants: 3 killed, ...  Mutation score 100.0%
   truth in the user's tree after a rebuild: ./tt exits -6 (red baseline)
```
**Fix:** preserve mtimes when copying (`cp -a`/`-p`, the engine already shells out to `cp` for links); then the copy behaves like the original at baseline and the mutant write (now) is still newer than everything.

### 1.9 (Medium) Test process dying by signal = RuntimeError (and retires workers)
**Where:** `unix.rs:37-44` (`status_json`: signal → `Died`), `runner_command.ospml:61-65` (`Died` → `Crashed` → `RuntimeError`), `workers.ospml:62-65` (`isRunnerCrash`), `:93` (two in a row retire the worker).

**Mechanism:** a C test using `assert`, a mutant causing SIGSEGV/SIGBUS, a VM crash — the fault is *detected by the suite*, but it is recorded as the runner crashing; excluded from the score, and two such kills retire a worker (all retired → run fails).

**Repro** (`e_signal.py` E3 variant, `--test ./test` directly): `{"Died":"killed by signal 6"}` → `2 runtime error` → `RUN FAILED ... score would be wrong`, `score n/a`. (Through `sh test.sh` the shell maps it to 134 and it is Killed — so the verdict depends on whether the user wrapped the command in a shell.)

**Fix:** a signal death of the **test** command after a green build is a detected fault (count as `Killed`/`Timeout`-like, with the signal in `statusReason`); keep `RuntimeError` for helper/build-phase failures.

### 1.10 (Medium) `--threshold`/timeout foot-guns
Covered in 1.5 (`--deadline-factor 0 --deadline-slack 0` → 1 ms → "100%").

---

## 2. Paths to a false **Survived**

- **2.1 Stale caches (1.4):** 5/8 killer mutants survived in `b_stale_pyc.py`.
- **2.2 Persisted state (1.6):** `3 survived`, score 0%.
- **2.3 (Medium) The build never sees the copy** — `jk.py` (R-K): the copied `build/paths.sh` holds `SRCDIR=<original project>` (what `configure`/cmake `CMAKE_HOME_DIRECTORY`/bazel `bazel-*` symlinks do); `cc` compiles the **original** `calc.c`; `('k1', 'Survived', 232)`, score 0%, original untouched. No check that the mutated file was consumed. Fix: the canary from 1.2.
- **2.4 Splice offsets for CRLF/unicode: verified correct.** `substring` is byte-indexed (`sem` probe: `"é + c\n"` → `byteLength 7`, `substring(3,4) = "+"`), `readFile` keeps invalid UTF-8 bytes, a span crossing a CRLF that a generator normalised fails the `found == mutant.original` check (`splice.ospml:8-13`) → RuntimeError, never a wrong edit. Residual: a generator reporting character offsets passes the check only if the shifted bytes coincide (e.g. `a--b`), then the wrong token is mutated; a per-file hash of the bytes the generator read (the model has `contentHash` but the reply does not carry it) would close it.
- **2.5 Mutant not actually written:** `writeFile` truncates and creates (verified); a NUL byte in a source makes `readFile` fail → every mutant of that file is RuntimeError (honest). A symlink in the copy is followed (3.3).
- **2.6 `removeTree`/workspace:** n/a.

---

## 3. Missing from the score, counted twice, or the wrong tree written

- **3.1 Counted twice** (`discover.ospml:85-87` checks paths only): `fhi_misc.py` R-F — the same killer listed as `k1` and `k1-copy` → `2 killed`, `MutantsListed total 3`. A mutant present in both `mutants` and `skipped` is both `Ignored` and run. Fix: refuse duplicate ids/edits in `generationRefusal` (the model already plans "mutants identical to each other run once").
- **3.2 Missing:** every CompileError/RuntimeError exclusion in §1 (1.1, 1.3, 1.9). Honest but total: NFC vs NFD file names — on APFS a file stored NFD is listed NFD; a reply naming it NFC is refused whole (`the generator replied about 'café.src', which it was not sent`, exit 2).
- **3.3 (Medium) The user's tree *can* be written** (`workspace.ospml:143-157`, `writeFile` follows symlinks; `unlinked` guards only the *project* at discovery, never the copy between mutants): `l_symlink.py` — a one-time `ln -sf <original>/calc.src calc.src` in the build; the next mutant is written through the link: `user's calc.src while the mutant ran: 'a - b\n'`. The restore puts it back, but a kill, crash or restore failure in that window leaves the user's file mutated. Fix: write via a temp file + `rename` (never follows a destination symlink) and refuse when `edit.path` is not a regular file.
- **3.4 Cleanup** (`cli.ospml:62-68`): `jk.py` R-J — SIGKILL during the run leaves `events.jsonl` + `workspace/` (processes were correctly killed). Q: a read-only directory left by a test makes `removeTree` fail, the `_ =>` swallows it, exit 0, `workspace copy still on disk: True`. [SAFETY-CLEANUP] says no scratch folder remains.

---

## 4. Helper and process handling (`mutantkit-exec`)

- **4.1 (Medium) Group, not tree** — `unix.rs:29-35,51-57`: a grandchild that calls `setsid()` (daemonising servers, double-fork tools) is in another group; it survives the deadline and the run. Worse, it inherits the helper's stdout/stderr **pipes** (Osprey `runArgv` captures them), so the engine waits for EOF after the helper has already written its status. `d_leak.py`:
  - pipes inherited: `engine still blocked after 25s (test command itself took <1s; deadline 1.5s)` — **no deadline covers this**.
  - redirected `>/dev/null 2>&1`: run returns in 0.3 s but `daemon alive after the run` (one per baseline+mutant).
  Fix: have the helper redirect the child's stdio to a file (`--stdout`, which `c86144f` just added for plugin programs) so the engine never depends on pipe EOF; track descendants while the parent is alive (poll `pgrep -P` each tick and kill remembered pids too).
- **4.2 Signal exit mapping** — 1.9.
- **4.3 Verified fine:** parent-death kill on engine SIGKILL (ps shows helper, `sh`, `sleep` all gone within 0.3 s), unique status files per (worker, mutant), missing/garbage status → `Died` → RuntimeError, `O_NOFOLLOW` on the status path, exit-code mapping, 50 ms overshoot of the deadline.

---

## 5. Why the run is slow, and what `--jobs N` must guarantee

**Measured** (`perf.py`, `t5_events.py`, `t3/t4`, trivial `true` commands):
- Engine floor **~120 ms per mutant** with `--jobs 1`: two helper spawns, each with a 50 ms `POLL_INTERVAL` (`main.rs:13`, `unix.rs:67-71`) → ~60 ms per command for a 2 ms command. For dart_logging (44 mutants / 37.9 s = 860 ms per mutant) that is ~14%; for a fast Python/JS suite it is most of the time. The rest is `dart test` cold start + kernel compile + run per mutant; the 66 s run added an analyzer pass per mutant. Use a blocking `waitpid` + timer thread (or `kqueue`) in the helper.
- `events.jsonl` is rewritten whole per event (`run.ospml:61-67`): 6000 mutants → **6.4 GB written**, per-mutant time 122 ms → ~196 ms and growing (osprey#778 is open). `indexMutants` (`workers.ospml:169-170`) is O(n²) via `listLength` per element.
- Full build + full suite per mutant, no coverage/selection/schemata yet (by design at this phase).
- Parallel: extra copies are made **sequentially after the baseline** and are **cold** (1.3); copy costs ~1.5× `cp -R` (20k files: 4.7 s vs 3.0 s; one `chmod`/`cp -P` spawn per executable/symlink). The whole test output is captured in memory and discarded — a `CompileError`/`RuntimeError` carries no output excerpt, which is why the 36 dart compile errors were invisible.

**A correct `--jobs N` must guarantee** (beyond the one-copy-per-worker and per-(worker, mutant) status names it already has):
1. **Warm copies before dispatch**: run the build (ideally a test) in every extra copy outside any mutant deadline; derive deadlines from those warm measurements (fixes 1.3).
2. **Deadlines measured under the mutants' concurrency**, with a confirmation re-run before a Timeout counts (fixes 1.5); a floor on deadlines.
3. **Deterministic, single-writer events** (✓ `flushReady`), appended not rewritten; results and `RunFinished` only after every worker exits (✓), and a worker that dies without replying (fiber `spawn(deadline:)`) must not leave `coordLoop` blocked on `recv` forever — add a timeout / propagate the fiber error.
4. **Equivalent copies**: same mtime profile (1.8), same caches, same `.git`-less layout; a per-worker drift check against the discovery hashes (1.7) and a canary mutant per worker (1.2).
5. **Process hygiene per worker**: no dependence on pipe EOF; descendants killed (4.1).
6. **Cleanup failures surfaced** and stale `workspace/` removed on the next `report` (3.4).
7. **Score integrity gates independent of `--jobs`**: excluded share, duplicate ids, `n/a` never passes (1.1, 3.1).

---

## Verified not broken (so nobody re-checks)
Byte-exact splicing incl. multibyte and CRLF files; `writeFile` truncates; invalid UTF-8 preserved; NUL → RuntimeError for that file only; a cut `events.jsonl` → exit 2 (incomplete); helper parent-death kill; status files never reused; `floor`/one-decimal score printing on HEAD (`90.9%`, the `90.909…%` in `dart-out.txt` came from the pre-`408ba2a` binary).
