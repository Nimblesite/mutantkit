# Osprey gaps and temporary workarounds

Live tracker of compiler and runtime gaps in the pinned Osprey release (`0.47.0`, [DEPEND-OSPREY-PIN]), the temporary workarounds keeping MutantKit working until each issue ships, and the legacy Rust crates waiting on them ([DEPEND-OSPREY], [ARCH-OSPREY-ONLY]).

The specification ([framework.md](../specs/framework.md)) states best practice only and assumes every issue below is fixed. Once an upstream issue ships, replace the workaround, remove its row here, and tick the matching item in [framework.md](framework.md).

## Legacy Rust crates under `src/toolchain/` [ARCH-OSPREY-ONLY]

One legacy Rust crate remains under `src/toolchain/` from before Rust was banned (`mutantkit-ospreyast` was replaced by `src/osprey/packages/generator-osprey` and deleted; `mutantkit-treesitter` and `packs/` were deleted when `src/osprey/packages/generator-python` replaced them; `mutantkit-model` was deleted once `@mutantkit/model` covered the shared round-trip corpus). Nothing is added to it; it is replaced in Osprey and deleted as soon as the upstream process builtins ship:

| Legacy crate | Replaced by |
| --- | --- |
| `mutantkit-exec` | Osprey's own process builtins when [osprey#786](https://github.com/Nimblesite/osprey/issues/786), [#787](https://github.com/Nimblesite/osprey/issues/787) and [#788](https://github.com/Nimblesite/osprey/issues/788) ship ([RUNNER-COMMAND-EXEC]) |

When the last crate goes, so do `Cargo.toml`, the Rust CI jobs, clippy, `cargo-llvm-cov` and the Rust coverage floor; the one version ([RELEASE-VERSION]) moves to the Osprey package manifest.

### Interim process helper (`mutantkit-exec`)

Until [osprey#786](https://github.com/Nimblesite/osprey/issues/786), [#787](https://github.com/Nimblesite/osprey/issues/787) and [#788](https://github.com/Nimblesite/osprey/issues/788) ship, every build, test and program-plugin command runs under `mutantkit-exec --deadline-ms <n> --status <new-file> [--stdin <file>] [--stdout <new-file>] [--stderr <new-file>] -- <argv>` (`src/toolchain/crates/mutantkit-exec`).

- Starts the command with no shell in its own process group (a Job Object on Windows), kills the whole group at the deadline, and kills it when its own parent dies ([SAFETY-CLEANUP]).
- On macOS, tracks `ppid`/`pgid`-reachable descendants and double-forked `setsid()` orphans retaining the inherited `MUTANTKIT_EXEC_ID` environment marker (via `KERN_PROCARGS2`).
- Opens `--stdin` without following symlinks and creates `--status`, `--stdout`, and `--stderr` exclusively (`create_new`) before spawn, refusing any existing file, FIFO or link and never reopening `--status` by path or inheriting pipes that a descendant could hold open ([SAFETY-INPUT]).
- Writes one `CommandEnd` line (`Exited`, `TimedOut`, or `Died`, always `Died` on signal interruption) through its kept descriptor. The engine reads `--status` only when `mutantkit-exec` exits 0; a non-zero exit or missing/unreadable status line is `RuntimeError` for a runner command and stops the run for a generator ([SCORE-HONEST]).
- Discovered via `--exec`, then `MUTANTKIT_EXEC`, then `PATH`. Deleted the release after all three Osprey issues ship.

## Current Osprey 0.47.0 and typeDiagram gaps

| Required capability | Status on 0.47.0 & temporary workaround | Upstream issue |
| --- | --- | --- |
| Kill a process tree at a deadline | Partial: `killProcess` kills a `spawnProcess` child's process group, but `spawnProcess` runs a shell string with no `argv`/`cwd` and misses `setsid()` descendants. Kept behind `mutantkit-exec` ([RUNNER-COMMAND-EXEC], [RUNNER-TIMEOUT]) | [osprey#765](https://github.com/Nimblesite/osprey/issues/765) (shipped 0.47.0), [#786](https://github.com/Nimblesite/osprey/issues/786), [#787](https://github.com/Nimblesite/osprey/issues/787) |
| Children die with a killed parent | Partial: direct children and same-group grandchildren die on `SIGKILL`, but descendants in a new session or process group survive. Kept behind `mutantkit-exec` ([SAFETY-CLEANUP]) | [osprey#770](https://github.com/Nimblesite/osprey/issues/770) (shipped 0.47.0), [#787](https://github.com/Nimblesite/osprey/issues/787) |
| Killable non-shell `argv`+`cwd` with file/null stdio and no pipe hang | Missing: `runArgv` blocks with no kill handle, offers no file/`/dev/null` stdio, and hangs on EOF if a new-session grandchild inherits its capture pipes. Worked around by `mutantkit-exec` ([RUNNER-COMMAND-EXEC]) | [osprey#786](https://github.com/Nimblesite/osprey/issues/786) |
| Kill descendants across sessions / process groups | Missing: `killProcess` and parent-death cleanup only signal `-pgid`, leaving `setsid()` / `setpgid(0, 0)` grandchildren alive. Worked around by `mutantkit-exec` ([SAFETY-CLEANUP]) | [osprey#787](https://github.com/Nimblesite/osprey/issues/787) |
| Distinguish exit code, signal number, and timeout kill | Missing: `awaitProcess` returns `-1` for all signal deaths (`SIGSEGV`, `SIGABRT`, `SIGKILL`) and `killProcess`, while `runStatus` collides `128 + sig` with normal exit codes. Worked around by `mutantkit-exec` ([RUNNER-COMMAND-EXEC], [RUNNER-OUTCOME]) | [osprey#788](https://github.com/Nimblesite/osprey/issues/788) |
| Call a C library in process (multi-parameter externs, structs by value, pointer reads) | Missing: blocks Rank 1 in-process C-interface example generators ([GENERATOR-PARSER]) | [osprey#795](https://github.com/Nimblesite/osprey/issues/795), [#796](https://github.com/Nimblesite/osprey/issues/796), [#798](https://github.com/Nimblesite/osprey/issues/798) |
| SHA-256 in the standard library | Missing: implemented locally in `@mutantkit/model` ([MODEL-MUTANT-ID]) | [osprey#771](https://github.com/Nimblesite/osprey/issues/771) |
| Symlink-aware directory entry kind and non-following file ops | Missing: `listDir`, `kindOf` and file functions follow symlinks. Worked around with system `find` (refuse symlinked source files before reading) and `cp -P` (preserve links in workspace copies) ([SAFETY-INPUT], [EXEC-WORKSPACE]) | [osprey#493](https://github.com/Nimblesite/osprey/issues/493) (item 1) |
| TOML decoder in the standard library | Missing: blocks `mutantkit.toml` ([CONFIG-FILE]); `mutantkit list` and `mutantkit run` take CLI flags (`--source`, `--exclude`, etc.) in the meantime ([SCOPE-FILES]) | [osprey#774](https://github.com/Nimblesite/osprey/issues/774) |
| Prove a package's own functions (`osprey prove check`) | Missing: theorems cannot name MutantKit Osprey functions yet. Worked around by proving line-for-line mirrors in Lean (`proofs/MutantKit.lean`, checked by `make _proofs`) plus end-to-end tests pinning the same properties ([PROOF-ENGINE]). Mirrored so far: score, outcome-to-status, deadline, load rule, splice round-trip, strictly advancing copy mtimes, workspace drift detection, HTML escaping safety, mutant-line placement, and ML CST parser Pratt precedence / span / error-propagation / recovery-progress invariants; not yet: test selection | [osprey#775](https://github.com/Nimblesite/osprey/issues/775) |
| Compiler-checked bounded types and effect contracts (`types=bounded`, `@bound`, `@requires`, `@ensures`) | Not enforced on 0.47.0: out-of-range calls compile (`--check --warnings-as-errors`, `--analyse`) and run in `.osp` and `.ospml`. No unchecked annotation is written until enforced ([PROOF-ENGINE]) | [osprey#781](https://github.com/Nimblesite/osprey/issues/781) |
| Canonical path (`realPath`) and setting file mode (`setFileMode`) | Missing (`fileMode` reads only). Worked around by system `realpath` for the run-folder check ([SAFETY-SOURCE-UNTOUCHED]) and `cp -Pp` on workspace copy ([EXEC-WORKSPACE]) | [osprey#777](https://github.com/Nimblesite/osprey/issues/777) |
| Read and set file modification time (`fileMtime`, `setFileMtime`) | Missing. Worked around by `cp -Pp` when copying and `stat` + `touch -d` to advance every mutant write and restore past any previous second ([EXEC-WORKSPACE]) | [osprey#782](https://github.com/Nimblesite/osprey/issues/782) |
| Unicode NFC normalization (`normalizeNfc`) | Missing. Worked around by calling core `perl` (`Unicode::Normalize`) only when a non-ASCII generator reply path does not exact-match a discovered file ([SAFETY-INPUT]) | [osprey#785](https://github.com/Nimblesite/osprey/issues/785) |
| Append to a file (`appendFile`) | Missing. Worked around by rewriting `events.jsonl` whole on each event ([REPORT-EVENTS]); a kill mid-rewrite leaves a truncated stream that `mutantkit report` marks incomplete or refuses ([SCORE-HONEST]) | [osprey#778](https://github.com/Nimblesite/osprey/issues/778) |
| Logical CPU core count (`cpuCount`) | Missing. Worked around by reading `NUMBER_OF_PROCESSORS` on Windows or running `getconf _NPROCESSORS_ONLN` on POSIX to default `--jobs` to half the cores ([EXEC-WORKERS]) | [osprey#780](https://github.com/Nimblesite/osprey/issues/780) |
| Named function passed where a generic closure is expected | `osprey test` refuses what `--check` accepts; engine wraps such functions in a lambda | [osprey#773](https://github.com/Nimblesite/osprey/issues/773) |
| Per-test coverage from `osprey test` | Missing: per-suite coverage only; `osprey-test` falls back to one filtered run per test case ([RUNNER-SHIPPED], [RUNNER-CAP-PERTEST]) | [osprey#772](https://github.com/Nimblesite/osprey/issues/772) |
| O(1) byte indexing on strings (`byteAt`) | Missing: `byteAt` scans O(N) per call on 0.47.0, making direct linear string scans O(N²). `@mutantkit/parser-osprey-ml` splits strings once into `List<int>` (`mlLexBytes` / `mlParseBytes`) for strict O(N) parsing via O(1) `listGet` ([GENERATOR-OSPREY]) | [osprey#800](https://github.com/Nimblesite/osprey/issues/800) |
| Exact AST spans across all nodes and flavors in `--ast-json` | Missing: `Unary`, literals, `Match`, `Call` and member nodes have no `position`; statement/declaration nodes have start-only `position`; `--flavor python`/`typescript` report `Binary.position` at the left operand instead of the operator; `--flavor dart` lowers integer `+`/`-`/`*`/`~/` to position-less `Call` nodes and injects `dart_core`. `mutantkit-ospreyast` (`src/osprey/packages/generator-osprey`) now parses `osprey-ml` in process via `@mutantkit/parser-osprey-ml` (`src/osprey/packages/parser-osprey-ml`, exact byte spans, zero subprocess spawns) and keeps default `.osp` on `osprey --ast-json`, advertising only `osprey` and `osprey-ml` until fixed ([GENERATOR-OSPREY]) | [osprey#790](https://github.com/Nimblesite/osprey/issues/790) |
| Osprey types and tdbin codecs from the `typediagram` CLI | `typediagram-core` emits Osprey ML (`generateOspreyModule`), not yet exposed via the CLI; Osprey tdbin codec is missing. Program plugins use `--protocol json` until it lands ([MODEL-SOURCE], [PROTOCOL-FRAMING]) | [typeDiagram#96](https://github.com/Nimblesite/typeDiagram/issues/96) |

## Verified capabilities (already present)

- **Start a process from an argument list, in a folder, capturing output:** present (`runArgv`).
- **Many child processes at once from fibers:** measured on 0.46.2 — 16 fibers, ten minutes, 486,921 `runArgv` runs all correct, open handles flat, no child left.
- **Directory tree copy:** written in Osprey over `listDir` and byte file functions — measured on 0.46.2 at 10,000 files in 1.83 s against 1.96 s for `cp -R`.
