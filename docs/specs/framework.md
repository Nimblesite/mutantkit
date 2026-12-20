# MutantKit framework

MutantKit is a mutation testing framework for any programming language and any test tool. It is written in [Osprey](https://www.ospreylang.dev/). The engine knows nothing about a language: it schedules work, applies edits, enforces deadlines, computes the score and writes reports. Everything that knows a language or a test tool is a plugin behind one contract.

The reasons for each decision are in [the research](research.md), cited by key.

## Goals [GOALS-SCOPE]

- **One engine, every language.** Adding a language is adding one small program, a generator, over that language's own parser ([GENERATOR-PARSER]). Adding a test tool is adding a runner. Neither touches the engine.
- **A verdict you can trust.** A survivor is a real hole in the tests, a kill is a real kill, and a failure of the tooling is never either ([SCORE-HONEST]).
- **Fast enough to run on every pull request** ([SCOPE-DIFF], [SCHED-SELECT], [INCR-CACHE]).
- **Never damages a project** ([SAFETY-SOURCE-UNTOUCHED]).
- **dart_mutant and Osprey's own mutation testing are both thin layers over it** ([MIGRATE-DART-MUTANT], [MIGRATE-OSPREY]).

### What it is not [GOALS-NON]

- Not a test framework, a fuzzer or a coverage tool.
- Not a code-quality score for people: the unit of output is the surviving mutant, with the test that should have caught it.
- No weak mutation, no predicted verdicts, no higher-order mutants in the first release ([Howden1982], [Zhang2016], [Jia2009] in the research say why).

## Architecture [ARCH-ROLES]

Four roles. The engine is the only one that is not replaceable.

```mermaid
flowchart LR
  subgraph engine [Engine, Osprey]
    plan[Plan] --> schedule[Schedule] --> apply[Apply edit in a workspace copy] --> judge[Judge and score]
  end
  gen[Generators: where can this code be wrong?] -- mutants --> plan
  apply -- run this workspace --> run[Runner: build it, test it]
  run -- outcome --> judge
  judge -- events --> rep[Reporters]
```

| Role | Knows | Does not know | Examples |
| --- | --- | --- | --- |
| **Engine** | The [model](../models/mutation.td), time, files, processes | Any language, any test tool | `mutantkit` |
| **Generator** | The syntax of one or more languages | How the project is built or tested | `osprey`, `python`, dart_mutant's `dart` |
| **Runner** | How to build and test one kind of project | What a mutant means | `dart-test`, `osprey-test`, `command` |
| **Reporter** | An output format | Anything else | `elements-json`, `html`, `junit`, `markdown` |

### Osprey only [ARCH-OSPREY-ONLY]

Rust is banned from this repository, and so is any other compiled language in its place. The engine, every generator, every runner and every tool in this repository is written in Osprey. A generator that must be written in its own language to reach that language's parser ([GENERATOR-PARSER], rank 2) lives in that language's repository, not here. Scripts that only drive the build (shell, Python in `scripts/`) are not product code and ship nothing.

Three Rust crates remain under `src/toolchain/` from before this rule (`mutantkit-ospreyast` has been ported to `src/osprey/packages/generator-osprey` and deleted). They are legacy. Nothing is added to them; each is replaced in Osprey and deleted, in this order:

| Legacy crate | Becomes |
| --- | --- |
| `mutantkit-treesitter` and `packs/` | Deleted, not ported ([GENERATOR-PARSER]): the `python` example generator replaces it for the fixtures here ([GENERATOR-EXAMPLES]), and Dart's generator is dart_mutant's |
| `mutantkit-model` | Deleted with the last Rust program: the Osprey model code generated from [docs/models/mutation.td](../models/mutation.td) is the only one |
| `mutantkit-exec` | Osprey's own process builtins, when [osprey#786](https://github.com/Nimblesite/osprey/issues/786), [#787](https://github.com/Nimblesite/osprey/issues/787) and [#788](https://github.com/Nimblesite/osprey/issues/788) ship ([RUNNER-COMMAND-EXEC]) |

When the last crate goes, so do `Cargo.toml`, the Rust CI jobs and the Rust coverage floor; the one version ([RELEASE-VERSION]) moves to the Osprey package manifest. Where Osprey cannot yet do what a port needs, that is an Osprey issue in [DEPEND-OSPREY], never a reason to keep or write Rust.

### Generator and runner are independent [ARCH-AXES]

A project picks generators by the languages of its files and a runner by how it is tested. The two choices do not constrain each other. This is what lets one Dart generator serve both ways of running Dart:

| Project | Generator | Runner |
| --- | --- | --- |
| Dart on the Dart SDK | `dart` | `dart-test` |
| Flutter app | `dart` | `flutter-test` |
| Dart compiled by Osprey (the Dart flavor) | `dart` or `osprey` | `osprey-test` |
| Osprey in any flavor | `osprey` | `osprey-test` |
| A language nobody has written a runner for | its generator | `command` |

A project may use several generators at once: one per language, plus a `Learned` one ([GENERATOR-LEARNED]).

### Where a plugin runs [ARCH-PLUGIN-FORMS]

A plugin has one of two forms, and the engine treats them alike:

- **Linked.** An Osprey package the engine build depends on, exporting the functions of [PROTOCOL-MESSAGES] directly. The runners MutantKit ships are linked.
- **Program.** Any executable, in any language, that speaks [PROTOCOL-FRAMING] on standard input and output. A generator written in its language's own tooling is a program.

## Model [MODEL-SOURCE]

Every value that crosses a role boundary is declared once, in [docs/models/mutation.td](../models/mutation.td), in [typeDiagram](https://typediagram.dev/docs/language-reference.html). Osprey and Rust types and the tdbin codecs are generated from it. Hand-written copies are a defect.

The model names no language and no tool. `language`, `generator` and operator ids are strings a plugin declares.

### Span [MODEL-SPAN]

Byte offsets into the file exactly as read, half-open. Lines and columns are for people and reports only; the engine applies edits by byte.

### Source file [MODEL-SOURCE-FILE]

Path under the project root with `/` separators, and the SHA-256 of its bytes. A generator replies about the bytes it was sent the hash of, or is refused.

### Operator class [MODEL-OPERATOR-CLASS]

The shared vocabulary for what an operator does. Reports and filters group by it, so `--operators relational` means the same thing in every language.

### Operator [MODEL-OPERATOR]

An operator id is `<namespace>/<class>.<name>` and is never reused for a different change. `core/` ids mean the same edit in every language that has the construct. A generator's own namespace holds what only its language has.

### Mutant [MODEL-MUTANT]

One edit to one file. The engine verifies `original` against the bytes at `span` before applying anything; a mismatch is a `RuntimeError` for that mutant, never a silent skip.

### Mutant identity [MODEL-MUTANT-ID]

`id` is the first 16 lower-case hex digits of SHA-256 over six fields, in order: the file path, the operator id, `original`, `replacement`, the text of the enclosing declaration, and the 0-based decimal index of this occurrence within it. Each field is its UTF-8 byte length in decimal, `:`, its bytes, then `\n`, so no field can run into the next. In the declaration every run of space, tab, `\n` and `\r` becomes one space, and runs at either end are dropped. [tests/conformance/mutant-id-vectors.json](../../tests/conformance/mutant-id-vectors.json) holds inputs and ids every implementation must reproduce. It does not include a line number. Code moving up or down a file keeps its ids, so cached verdicts and suppressions survive unrelated edits.

### Skip reason [MODEL-SKIP]

A mutant that is not run stays in the report with the reason. Nothing disappears.

### Test, coverage, baseline [MODEL-TEST]

A test id is whatever its runner needs to run that test alone. Only the runner interprets it.

### Coverage [MODEL-COVERAGE]

Line coverage of the unmutated project, with the tests that reached each line when the runner can tell ([RUNNER-CAP-PERTEST]).

### Baseline [MODEL-BASELINE]

The unmutated project, built and tested once in a workspace copy.

### Status [MODEL-STATUS]

The seven verdicts. Names match [mutation-testing-elements](https://github.com/stryker-mutator/mutation-testing-elements) so existing dashboards read MutantKit's output.

### Result [MODEL-RESULT]

A mutant, its status, how long it took and whether the verdict came from the cache.

## Generators [GENERATOR-CONTRACT]

A generator answers one question: given these files, where could the code be wrong, and what would the wrong version be?

- It never writes a file and never runs a test.
- It returns only mutants that still parse and, where its parser knows the types, still type-check ([GENERATOR-PARSER]). A generator that cannot guarantee that says so in its conformance run and its mutants are build-checked first ([CONFORM-SUITE]).
- It is deterministic: the same files and operators give the same mutants in the same order.
- It marks arid and suppressed code itself, as `Skipped`, because only it understands the syntax ([FILTER-ARID], [FILTER-SUPPRESS]).

### Capabilities [GENERATOR-CAPS]

`GeneratorInfo` lists the languages, file suffixes and operators a generator offers and whether it can weave schemata ([EXEC-SCHEMATA]). The engine routes each file to the generators that claim its suffix.

### How a generator reads code [GENERATOR-PARSER]

A generator needs a tree of the file with exact byte spans and, wherever the language has them, the types. Mutants are source edits, never edits of compiler output ([Hariri2019]), and never text rules without a tree ([Groce2018]). The parser is chosen by this ladder; a generator takes the first rung its language has and says which in its own spec.

| Rank | Parser | Use it when | Examples |
| --- | --- | --- | --- |
| 1 | **The language's own front end, in process, over the C interface its owners publish** | The first party ships its parser as a library with a C interface | [libclang](https://clang.llvm.org/doxygen/group__CINDEX.html) for C, C++ and Objective-C; [Prism](https://github.com/ruby/prism) for Ruby |
| 2 | **The language's own front end, by its own tool** | It has no C interface: the compiler prints its tree, or the parser is a library in the language itself | `osprey --ast-json`; Python's [`ast`](https://docs.python.org/3/library/ast.html) run by the project's interpreter; a generator written in Dart on the SDK's [analyzer](https://pub.dev/packages/analyzer), in Go on [`go/parser`](https://pkg.go.dev/go/parser), in C# on Roslyn |
| 3 | **A parser written for MutantKit: recursive descent, precedence climbing for expressions** | No first-party parser can be reached, and the language is small enough to write and keep in step ([Pratt1973], [Ford2004]) | A configuration or query language; a young language with no tooling |
| 4 | **A third-party, syntax-only grammar (tree-sitter and the like)** | Last resort, with the reason written in that generator's spec | Only the cases below |

**Why the first party first.** The people who own the language keep its parser correct, fast and current, so MutantKit maintains none of it ([Deb2024] on why single-language tools are abandoned). It is the parser the project's compiler uses, so the tree is the truth, not a second opinion. It knows the types, so a generator emits a mutant only where the edit still type-checks instead of paying a build to find out ([Just2011], [Vercammen2023], [OPERATOR-DEFAULT-SET]). And it is the route to schemata ([EXEC-SCHEMATA]). A generator uses the front end of the toolchain the project is built with, at that version, never a copy bundled with MutantKit.

**Rank 1 over rank 2** is speed: no process per run and no tree printed and read back.

**Rank 3** is a real choice, not a failure. Most production compilers parse this way (GCC, Clang, Go, Roslyn, Dart's own front end): it is fast, and a person can read and change it. Such a parser is accepted only with a corpus the language's real compiler also accepts, and a test that every default mutant of that corpus compiles ([CONFORM-SUITE]).

**Rank 4 needs a special reason**, and "another tool uses it" is not one. A tree-sitter grammar is written by a third party, trails the language, has no types, and is built for an editor's problem (reparsing after each keystroke, [Wagner1998]) that a generator does not have. The reasons that count:

- the code must be mutated while it does not compile, and only an error-tolerant parser reads it;
- no first-party parser exists and the grammar is too large for rank 3;
- one generator must cover many languages at once with `core/` operators only, where syntax is enough ([Deb2024]).

A rank 4 generator's mutants are always built before they are tested, and its conformance run reports the share that did not compile.

### What generators share [GENERATOR-SHARED]

A generator per language must not become a tool per language ([Deb2024]). Everything that is not parsing is written once, as an Osprey library every generator in this repository links: the contract and its framing ([PROTOCOL-FRAMING]), mutant ids ([MODEL-MUTANT-ID]), the `core/` operator tables ([OPERATOR-DEFAULT-SET]), suppression comments ([FILTER-SUPPRESS]), the span check that refuses an edit whose `original` is not at its span, and the input checks ([SAFETY-INPUT]). A new generator is a parser binding and a walk that names nodes: operator here, condition there, call statement there. A generator in another language reimplements only the contract, and [CONFORM-SUITE] holds it to the same behaviour.

### The generators in this repository [GENERATOR-EXAMPLES]

MutantKit is the framework. It ships examples that prove the contract on unrelated languages, not a product for each language:

| Generator | Rank | Proves |
| --- | --- | --- |
| `osprey` ([GENERATOR-OSPREY]) | 2: the compiler's printed tree | A compiler's own tree, with five surface syntaxes over it |
| `python` | 2: `ast`, run by the project's interpreter | A second, unrelated language through its own parser; a dynamically typed language |
| One over a C interface | 1 | The in-process path, on a parser its language's owners publish |

Dart's generator belongs to dart_mutant, written in Dart on the SDK's analyzer (rank 2), so it has Dart's types ([MIGRATE-DART-MUTANT]). Nothing in this repository parses Dart.

### The Osprey generator [GENERATOR-OSPREY]

Osprey's compiler already parses every flavor to one canonical tree and prints it (`osprey <file> --ast-json`). The long-term, type-aware Osprey generator will live in the Osprey repository, walk that tree, map each node back to its source span, and apply an operator only where the replacement still type-checks across the default, ML, Python, TypeScript and Dart flavors.

Until the Osprey repository ships that type-aware generator, an Osprey program plugin (`mutantkit-ospreyast`, under `src/osprey/packages/generator-osprey`) lives in this repository ([ARCH-PLUGIN-FORMS]). It runs the pinned compiler with `--ast-json`, verifies that the exact source bytes at each `Binary` node's span match the operator before emitting a mutant (skipping nodes whose span is absent or does not match, never guessing), and obeys the shared identity, suppression and input-safety rules ([GENERATOR-SHARED]).

A Dart file can therefore be mutated by two generators: dart_mutant's on any Dart, the Osprey generator on Dart that Osprey compiles. [CONFORM-SUITE] compares them on the same corpus.

### Learned generators [GENERATOR-LEARNED]

A generator may propose mutants from a language model or from mined bug fixes ([Tufano2019], [Degiovanni2022], [Tip2025], [Beller2021]). Its operators have class `Learned`, are off unless named, carry a `confidence`, and are reported in their own row and never mixed into the default score. Because a model does not give the same answer twice, the mutants of a learned generator are written to the run folder in full and a rerun replays that record instead of asking again. dart_mutant's AI suggester becomes one such generator, usable for any language. The engine never calls a model.

### Default operator set [OPERATOR-DEFAULT-SET]

On by default, in every language that has the construct ([Offutt1996], [Coles2016]):

| Id | Change |
| --- | --- |
| `core/arithmetic.swap` | `+`↔`-`, `*`↔`/`, `%`→`*` |
| `core/relational.boundary` | `<`↔`<=`, `>`↔`>=` |
| `core/relational.negate` | `==`↔`!=`, `<`→`>=`, `>`→`<=`, `<=`→`>`, `>=`→`<` |
| `core/logical.swap` | `&&`↔`\|\|` |
| `core/unary.remove` | `!x`→`x`, `-x`→`x` |
| `core/conditional.force` | a condition → `true`, → `false` |
| `core/literal.boolean` | `true`↔`false` |
| `core/return.default` | a returned value → the type's default, where the generator knows the type |
| `core/call.remove` | a call statement whose result is unused → nothing |

Off by default: every other relational replacement, assignment and bitwise swaps, string and numeric literal changes, statement deletion, and each generator's own operators unless it marks them default. `--operators all` turns everything on.

A default mutant must compile: one that does not costs a build and says nothing about the tests. A generator whose parser knows the types applies a default operator only where the result type-checks ([GENERATOR-PARSER]); one without types narrows the operator to the edits that are safe in its language and keeps the rest opt-in. Each generator's conformance test compiles every default mutant of its corpus with the real compiler and pins the few that still fail by name ([CONFORM-SUITE]).

### Arid code [FILTER-ARID]

Code whose mutants nobody would write a test for: logging and tracing calls, assertions of internal invariants, generated files, `toString`-style debugging output. Each generator declares its arid rules. An arid mutant is `Ignored` with the rule that matched ([Petrovic2018], [Petrovic2022]).

### Suppression [FILTER-SUPPRESS]

- A comment `mutantkit: ignore <operator id or class> -- <reason>` on or above a line suppresses matching mutants there. The reason is mandatory; a suppression without one is an error.
- `mutantkit.suppress.toml` suppresses by mutant id, again with a reason, for mutants judged equivalent by a person.
- A suppression that matches nothing is an error, so the list only shrinks.

### Equivalence rules [FILTER-EQUIV-RULES]

Equivalent mutants recur in a few syntactic shapes: a boundary change on a loop that exits by `break`, a change to a value that is overwritten before it is read, an operand swap on a commutative call ([Kushigian2024]). A generator declares such shapes, and a match is `Ignored` as equivalent with the rule named. A rule must be sound for its language: its conformance run proves each rule on a corpus where the matched mutants are known equivalent.

## Runners [RUNNER-CONTRACT]

A runner answers one question: does this workspace build, and do these tests pass in it?

- It is handed a workspace the engine has already prepared. It never edits source.
- It runs only inside that workspace and writes only there.
- It reports what happened ([RUNNER-OUTCOME]); the engine decides what that means.

### Capabilities [RUNNER-CAPS]

A runner declares what it can do. The engine uses the best strategy the capabilities allow and says in the report which one it used. A missing capability costs time, never correctness.

### Per-test coverage [RUNNER-CAP-PERTEST]

The runner can say which tests reached each line. With it the engine runs only those tests ([SCHED-SELECT]). Without it, line coverage still yields `NoCoverage`, and every test file that reaches the mutated file runs.

### Test selection [RUNNER-CAP-SELECT]

The runner can run a named subset of tests. Without it every mutant runs the whole suite.

### Outcome [RUNNER-OUTCOME]

`Passed`, `Failed`, `BuildFailed` or `Crashed`. The engine maps them to `Survived`, `Killed`, `CompileError` and `RuntimeError`. A runner that cannot tell a build failure from a test failure says so in its capabilities; the engine then builds the mutant first, as a separate step, so a mutant that does not compile is never counted as killed. After a green build, a test process killed by a synchronous program-fault signal that the mutant can trigger (`SIGILL`, `SIGTRAP`, `SIGABRT`, `SIGBUS`, `SIGFPE`, `SIGSEGV`) is `Failed` → `Killed` ([Coles2016], matching `dart_mutant` and avoiding a verdict difference between a direct test binary and a shell wrapper); external kills (`SIGKILL`, `SIGTERM`, `SIGINT`, `SIGHUP`), spawn or helper failures, and any crash during the build phase remain `Crashed` → `RuntimeError` ([SCORE-HONEST]).

### Deadline [RUNNER-TIMEOUT]

A mutant's deadline is `baseline time of the selected tests × 1.5 + 5 s`, both configurable, and never zero: every mutant has one. Past it, the engine kills the runner's whole process tree and records `Timeout`. A timeout counts as detected, because a mutant that makes the program hang is a fault the suite would notice ([Coles2016]).

Killing the tree is not optional: a test command is usually a shell that starts a compiler that starts a test binary. Osprey 0.47.0 shipped `killProcess` for `spawnProcess` ([osprey#765](https://github.com/Nimblesite/osprey/issues/765)), which runs via a shell with no `argv`/`cwd` and misses descendants in a new session ([osprey#786](https://github.com/Nimblesite/osprey/issues/786), [osprey#787](https://github.com/Nimblesite/osprey/issues/787)), so the engine still kills through a helper ([RUNNER-COMMAND-EXEC]).

### The command runner [RUNNER-COMMAND]

The runner for everything else: a build command and a test command from the configuration, exit code 0 means passed. Both are required: without the build, a mutant that does not compile fails the tests and would count as killed, so `mutantkit run` refuses to start ([RUNNER-OUTCOME], [SCORE-HONEST]). The build must be the compiler, not a linter: a lint promoted to an error (dead code, an unused name) makes a mutant that compiles a `CompileError` and hides a survivor. It has no capabilities, so it is slow and exact. Any project that has a test command and a way to compile can be mutation tested on day one.

### The process helper [RUNNER-COMMAND-EXEC]

Every build, test and program-plugin command runs under `mutantkit-exec --deadline-ms <n> --status <new-file> [--stdin <file>] [--stdout <new-file>] [--stderr <new-file>] -- <argv>`, a small Rust program in `src/toolchain/crates/mutantkit-exec`. It starts the command with no shell in its own process group (a Job Object on Windows), kills the whole group at the deadline, and kills it when its own parent dies, so a `SIGKILL`ed engine leaves no process behind ([SAFETY-CLEANUP]). For program plugins (such as generators, [GENERATOR-CONTRACT] [PROTOCOL-FRAMING]) and baseline output capture ([EXEC-PIPELINE]), `--stdin` feeds an existing file and `--status`, `--stdout`, and `--stderr` create new files exclusively (`create_new`) before spawn, refusing any existing file, FIFO or link and never reopening `--status` by path or inheriting pipes that a descendant could hold open ([SAFETY-INPUT]). It writes one line through its kept descriptor, the model's `CommandEnd`: `Exited` with the exit code, `TimedOut` with the deadline, or `Died` with why (always `Died` when interrupted by a signal, even if the child trapped it). The engine reads `--status` only when the helper exited 0; a non-zero helper exit or a missing/unreadable status line is `RuntimeError` for a runner command and stops the run for a generator, never a kill ([SCORE-HONEST]). The engine finds the helper by `--exec`, then `MUTANTKIT_EXEC`, then `PATH`.

The helper is a workaround for gaps in the Osprey runtime: [osprey#765](https://github.com/Nimblesite/osprey/issues/765) and [osprey#770](https://github.com/Nimblesite/osprey/issues/770) shipped process-group kill and parent-death cleanup in 0.47.0, but replacing the helper still waits on killable non-shell `argv`+`cwd` with file/null stdio ([osprey#786](https://github.com/Nimblesite/osprey/issues/786)), killing new-session descendants ([osprey#787](https://github.com/Nimblesite/osprey/issues/787)), and distinguishing exit codes from signal deaths and kills ([osprey#788](https://github.com/Nimblesite/osprey/issues/788)). It is deleted the release after all three ship.

### Shipped runners [RUNNER-SHIPPED]

| Runner | Runs | Per-test coverage | Selection | Tells build from test |
| --- | --- | --- | --- | --- |
| `command` | Anything | No | No | Yes: its build command is required |
| `dart-test` | `dart test` | Yes, from the VM's coverage per test file | Yes | Yes |
| `flutter-test` | `flutter test` | Yes | Yes | Yes |
| `osprey-test` | `osprey test`, under GC, ARC or ownership | Per suite today; per case by one filtered run each | Yes (`--filter`) | Yes |

`osprey-test` runs Dart-flavor projects exactly as it runs any other Osprey project.

## Execution [EXEC-PIPELINE]

One run, in order. Each step's output is the next step's input and is written to the run folder, so a run can be resumed and any step inspected.

1. **Discover.** Read the configuration, list the files in scope, hash them.
2. **Generate.** Ask each generator for mutants. Apply operator, scope and suppression filters.
3. **Baseline.** Copy the project, build it, run every test, measure coverage. A red baseline stops the run: mutation testing a failing suite means nothing. When the baseline build or test command fails or times out and wrote output, the engine reads a bounded tail from the helper's capture files (no pipes that can hang), escapes every untrusted byte safely ([SAFETY-INPUT]), saves the tail to `<run>/baseline-build.log` or `<run>/baseline-test.log`, and prints the last lines and file path.
4. **Plan.** Mark uncovered mutants `NoCoverage`, reuse cached verdicts, drop equivalents, sample, pick tests for each remaining mutant.
5. **Run.** Workers take mutants from the plan.
6. **Judge.** Map outcomes to statuses, compute the score.
7. **Report.**

### Workspaces [EXEC-WORKSPACE]

Each worker owns one copy of the project in a scratch folder. The copy preserves each file's mode and modification time (`cp -p` semantics) so stale build artifacts in the project do not look up to date at baseline. To test a mutant it verifies every discovered source file in the copy against its discovery SHA-256 hash, writes the mutated file there, calls the runner, verifies the mutated file kept the mutant bytes while running, writes the original bytes back, and re-verifies every discovered source file against discovery. Every write and restore sets a modification time strictly later than any second the file previously had or the current wall-clock second, so caches keyed on modification time and byte size always invalidate. Any source file that drifted or could not be restored stops the run (exit 2) and never records a verdict. Two workers never share a copy, so no file lock is needed and every worker can mutate the same file at once. Build caches inside a copy stay warm from one mutant to the next (unlike `dart_mutant`, which edits source files in place without checking whether a build or test modified them).

Copies are made by the configured `copy` globs. Version-control folders and the run folder are never copied. Only regular files, folders and links are copied: a named pipe, socket or device in the project is never opened, because reading one can wait for ever, so the copy does not have it; `report` shows no source for a listed file that has become one ([SAFETY-INPUT]).

### The user's tree is never written [SAFETY-SOURCE-UNTOUCHED]

The engine opens the project read-only. It writes only under the scratch folder and the report folder. A crash, a kill signal or a power cut leaves the project exactly as it was. The run folder is compared with the project by canonical path before anything is made, so one that leads into the project through `..`, a link or a relative path is refused. (dart_mutant mutates files in place and restores them afterwards; this rule replaces that.)

### Workers [EXEC-WORKERS]

`--jobs N` workers (at most `min(N, runnable mutants)`), each an Osprey fiber driving one runner process at a time in its own workspace copy ([EXEC-WORKSPACE]). The default is half the host's logical cores (at least 1), because each runner is usually parallel itself. When more than one worker would run, the engine proves the count with a side-by-side unmutated baseline across all active copies, warms their build caches, sets mutant deadlines from the slowest loaded copy, and halves the count on any failure down to 1, printing how many workers ran and why when fewer ran than requested ([EXEC-LOAD]). A worker whose runner crashes twice running is retired and its mutant becomes `RuntimeError`; every live worker receives `Shutdown` on every exit path.

### Load is never a kill [EXEC-LOAD]

A mutant's verdict is the same at `--jobs 1` and at `--jobs N`, on a busy machine and a quiet one. Running mutants side by side, or anything else the machine is doing, slows a command and can push it past its deadline or starve it; neither says anything about the mutant ([SCORE-HONEST]).

- **Judged alone.** A verdict that slowness can produce (`Timeout`, a build past its deadline, a runner crash) reached while another mutant ran is not final and is never recorded. When every worker has stopped, the unmutated project is run again alone: red means the machine or the suite is unstable and the run ends unfinished, never with a score. Green gives new deadlines, never shorter than the first, and each such mutant is run again alone under them. Only that verdict is recorded.
- **The suite must pass side by side.** Before any mutant, every worker runs the unmutated build and tests at the same moment. One that fails halves the workers and tries again, down to one; the deadlines come from the slowest of them. The terminal says how many workers ran and why.
- **Order.** Events are still written in mutant order: a mutant waiting to be judged alone holds back those after it.

### Schemata [EXEC-SCHEMATA]

When the generator can weave and the build is the slow part, the engine asks for one source per file with every mutant in it, each guarded by a switch: the mutant runs only when the environment variable the generator names holds its index. The workspace is built once, and each mutant is a test run with a different value. A mutant that would not compile alone is woven out and run the plain way ([Untch1993]).

Schemata are an optimization with a proof obligation: with the switch unset the woven program must behave as the original, checked by running the baseline on it.

### Nothing escapes [SAFETY-CLEANUP]

When the engine exits, by any route, no process it started is still running and no scratch folder remains. Child processes die with the engine ([RUN-PARENT-DEATH](https://github.com/Nimblesite/osprey/blob/main/docs/specs/tooling/TestRunner.md) is the same rule in Osprey's own runner). Osprey 0.47.0 kills a direct child's process group when the parent dies ([osprey#770](https://github.com/Nimblesite/osprey/issues/770)), but still leaves descendants in a new session alive ([osprey#787](https://github.com/Nimblesite/osprey/issues/787)), so the process helper stays in its own process group (shared with its child so Osprey's watchdog kills both on `SIGKILL`), isolates child stdio from the engine's pipes, tracks discovered descendants across sessions, and kills the tree ([RUNNER-COMMAND-EXEC]). On Linux (`PR_SET_CHILD_SUBREAPER`) and Windows (Job Objects) every descendant is guaranteed to be killed regardless of `setsid()` or double-forking; on macOS, where Darwin lacks `PR_SET_CHILD_SUBREAPER` and unprivileged `kqueue` `NOTE_TRACK`, the helper kills its process group, every `ppid`/`pgid`-reachable descendant, and every double-forked `setsid()` orphan reparented to PID 1 that retains its inherited `MUTANTKIT_EXEC_ID` environment marker (via `KERN_PROCARGS2`), while an env-scrubbed or SIP-exec'd double-forked `setsid()` orphan whose intermediate parent exits before a poll cannot be linked by unprivileged macOS APIs ([mutantkit#25](https://github.com/Nimblesite/mutantkit/issues/25)). Any leftover `workspace/` folder (from a `SIGKILL`ed engine or read-only directories created by a test) is unlocked without following symlinks and removed when building reports; if removal still fails, the error is surfaced with exit 2 and never swallowed. The round trip kills the engine mid-run and finds no process left and the project untouched.

### Untrusted input [SAFETY-INPUT]

A configuration file, a plugin reply and a source file are all untrusted. A path in any of them that leaves the project root or the scratch folder is refused. When a generator reply names a discovered file in another Unicode normal form (NFC vs NFD), the engine resolves it to the unique discovered on-disk path (exact byte match first, never guessing if ambiguous). Reports escape everything they print. Commands are run from an argument list, never through a shell, unless the configuration gives a shell command explicitly.

## Scheduling [SCHED-SELECT]

For each mutant, run only the tests that reach its line ([Zhang2013], [Coles2016]). No such test: `NoCoverage`, nothing runs.

### Order [SCHED-ORDER]

Within a mutant, tests that killed a neighbouring mutant in this run or the cached one go first, then the fastest first. Stop at the first failure. Across mutants, order is by file then offset, so output is stable.

### Sampling [SCHED-SAMPLE]

`--sample N` or `--sample P%` runs a random subset, stratified by file. The seed is printed and recorded; `--seed` replays the same subset ([Gopinath2016]). A sampled run's report says it is sampled and gives the interval on the score.

### One per line [SCHED-PER-LINE]

`--per-line 1` keeps at most one mutant per source line, chosen by a fixed operator priority. It is the default for diff-scoped runs, where a reviewer reads the survivors ([Petrovic2018]).

### Diff scope [SCOPE-DIFF]

`--since <ref>` mutates only lines changed since that commit. This is the mode for pull requests. Everything outside the diff is `Ignored` as out of scope and is not in the score. A change can also alter the fate of mutants elsewhere ([Ojdanic2023a]), so a cached mutant whose covering tests changed is re-run even when its own line did not.

### File scope [SCOPE-FILES]

`include` and `exclude` globs choose files. Tests, generated files and vendored code are excluded by each runner's and generator's defaults.

Until [CONFIG-FILE] lands, `mutantkit list` and `mutantkit run` accept repeatable `--source <path-or-glob>` and `--exclude <path-or-glob>` flags (never split on commas, so paths containing commas work verbatim):

- A plain entry (containing neither `*` nor `?`) matches that exact project-relative file or any file beneath that directory (`path == p` or `path` starts with `p/`).
- A glob entry matches `/`-separated path segments: `**` matches zero or more segments, `*` matches zero or more UTF-8 characters within one segment, and `?` matches one UTF-8 character within one segment.
- When `--source` is given, only files matching at least one `--source` entry are eligible; `--exclude` always wins over `--source`.
- Every `--source` and `--exclude` entry is untrusted input ([SAFETY-INPUT]): empty entries, backslashes, absolute paths, drive prefixes, and `.`, `..` or empty segments are refused before walking; empty suffixes (e.g. `""` or `".py,"`) are also refused before walking; a `--source` whose literal prefix crosses a symlink is refused before reading; discovery never descends into symlinks.
- Selecting zero files is an error (exit 2, [CLI-EXIT]), never an empty green run.
- Both `mutantkit list` and the terminal report state how many files were selected.

## Equivalent mutants [EQUIV-TCE]

When the runner can hash the built artifact, a mutant whose optimized build is byte-identical to the original's is `Ignored` as equivalent, and mutants identical to each other run once ([Papadakis2015]). No other mutant is ever declared equivalent by the engine; the rest is the user's call through [FILTER-SUPPRESS], because the question is undecidable ([Budd1982]).

### Advice is not a verdict [EQUIV-ADVICE]

A plugin may attach a likelihood that a survivor is equivalent, from a model or from reach, infect and propagate evidence ([Hu2026], [Shu2026]). The engine uses it only to order survivors in a report. It never changes a status or the score: model-based detectors that led their benchmark in 2024 degraded substantially on new data in 2026 ([Tandon2026]).

## Incremental runs [INCR-CACHE]

A verdict is reused when nothing that produced it has changed: the mutant id, the hash of its file, the hashes of the tests that ran, and the versions of the generator, the runner and the configuration. The cache is one file in the report folder, safe to keep in CI storage. `--no-cache` ignores it. A cached verdict is marked as cached in every report.

## Score [SCORE-DEFINITION]

- **detected** = killed + timeout
- **mutation score** = detected ÷ (detected + survived + no coverage)
- **covered score** = detected ÷ (detected + survived)

Both are percentages, absent when the denominator is zero. Only the engine computes them.

### What is not in the score [SCORE-INVALID]

`CompileError`, `RuntimeError` and `Ignored` are in neither numerator nor denominator. They are counted and listed.

### Tooling failures are never kills [SCORE-HONEST]

A mutant counts as killed only when a test ran and failed, or ran past its deadline. A crash of the runner, a full disk or a lost plugin is `RuntimeError`. If more than 1% of mutants end in `RuntimeError` the run fails whatever the score, because the number would be wrong. Likewise, excluding too many non-compiling mutants biases the score over the remaining few ([Papadakis2019]): if more than 25% (configurable via `--max-compile-error`) of attempted (non-`Ignored`) mutants end in `CompileError`, the run fails (exit 2) whatever the score, and the terminal report says how many failed to compile. A run whose events end without `RunFinished` stopped or was killed: the terminal report says it is incomplete and how many mutants have a verdict, and the run fails (exit 2) whatever the partial score. The elements report keeps the verdicts it has; its format has no field for an unfinished run.

### Threshold [SCORE-THRESHOLD]

`--threshold N` fails the run below a mutation score of `N`. `--ratchet <file>` fails it below the score recorded in that file and raises the file when the score rises, so the score only goes up ([Chekam2017]).

### Subsumption [SCORE-SUBSUMED]

`--matrix` runs every covering test against every mutant instead of stopping at the first kill, records the full kill matrix, and also reports the score over non-subsumed mutants only ([Ammann2014]). It costs several times a normal run and is meant for studying a suite, not for every pull request.

## Reports [REPORT-EVENTS]

The engine emits the `Event` stream of the model. A reporter is a function of that stream. Every report can be rebuilt from the run folder with `mutantkit report`, without rerunning anything.

### mutation-testing-elements JSON [REPORT-ELEMENTS]

The canonical report: the [mutation-testing-elements schema](https://github.com/stryker-mutator/mutation-testing-elements/tree/master/packages/report-schema), so the Stryker dashboard and its HTML viewer open it unchanged. MutantKit adds, under the schema's extension points: the seed, the operator set, the filters, the strategy used and each plugin's version. A score without these cannot be compared with another ([Papadakis2019]).

### Survivors first [REPORT-SURVIVOR]

Every human-facing report leads with the survivors: file, line, the change as a diff, the tests that ran and passed, and which nearby mutants those tests did kill (in the same file, at most three, nearest line first). Survivors are ordered by how actionable they are: covered before uncovered, default operators before others ([Kaufman2022]).

### Terminal report [REPORT-TERMINAL]

The terminal reporter prints survivors first ([REPORT-SURVIVOR]), then the counts with the selected file count ([SCOPE-FILES]) and score ([SCORE-DEFINITION]), then any honesty or incomplete-run warnings ([SCORE-HONEST]), and ends with one line naming both report paths (`mutation-report.html` and `mutation-report.json`). Every untrusted string is escaped ([SAFETY-INPUT]). Each mutant's edit (`original` and `replacement`) prints on one bounded line: only the first line (stopping before `\n` or `\r`, never printing `\x0a` or `\x0d`), capped at 60 escaped bytes without splitting a UTF-8 character or escape sequence, and suffixed with `...` when truncated or spanning multiple lines. The canonical `elements-json` report keeps the full replacement unchanged ([REPORT-ELEMENTS]).

### HTML report [REPORT-HTML]

The `html` reporter writes one self-contained `mutation-report.html` into the run folder, both at the end of `mutantkit run` and when rebuilt from `events.jsonl` by `mutantkit report` ([REPORT-EVENTS]), through the same refuse-a-link plain-file rule as `mutation-report.json` ([SAFETY-SOURCE-UNTOUCHED]). Ported from `dart_mutant`'s HTML report with MutantKit's offline design tokens (`docs/design/mutantkit.css`), it loads nothing over the network (no CDN fonts, scripts or external assets; inline CSS and a small self-contained script for theme switching and survivor filtering). It displays the mutation score and covered score (omitting the progress meter when the denominator is zero), counts for all seven statuses, an alert banner (`RUN INCOMPLETE` or `RUN FAILED`) for unfinished or dishonest runs ([SCORE-HONEST]), a survivors-first section with jump links and nearby kills ([REPORT-SURVIVOR]), a per-file totals table (files with survivors first and expanded by default), and every file's source with every mutant at its line (status badge, reason when present, operator id, and `original` → `replacement`). Every byte of source, file path, operator id, original, replacement, test id and status reason is untrusted and HTML-escaped, escaping `<`, `>`, `&`, `"`, `'`, C0 controls (other than `\t`/`\n`), DEL and C1 controls while keeping valid UTF-8 intact ([SAFETY-INPUT]).

### A survivor is a task [REPORT-AGENT]

The `markdown` and `events` reporters give each survivor as a self-contained task: the file and span, the change as a diff, the tests that ran and passed, the nearest test file, and the one command that re-runs only that mutant (`mutantkit run --mutant <id>`). A person or a coding agent can write the missing test and confirm the kill without a full run. This is the loop that works in production ([Harman2025], [Dakhel2024]): tests written to kill named mutants are accepted by engineers and catch faults that coverage-driven tests miss.

### Formats [REPORT-FORMATS]

| Reporter | For |
| --- | --- |
| `elements-json` | Dashboards and other tools |
| `html` | People; one self-contained file |
| `junit` | CI systems: one test case per mutant, a survivor is a failure |
| `markdown` | Pull-request comments and coding agents ([REPORT-AGENT]) |
| `terminal` | Progress while running, the summary after |
| `events` | Editors: the raw event stream, one JSON object per line |

## Protocol [PROTOCOL-MESSAGES]

The requests and replies of the model: `GeneratorRequest`/`GeneratorReply` and `RunnerRequest`/`RunnerReply`. One reply per request, in order. A linked plugin exports one function per request; a program plugin reads requests and writes replies.

### Framing [PROTOCOL-FRAMING]

A program plugin is started once and kept for the run. Messages are [tdbin](https://typediagram.dev/docs/tdbin.html) frames on standard input and output, generated from the model. Standard error is the plugin's log and is captured into the run folder. `--protocol json` switches to one JSON object per line, for writing and debugging a plugin; both encodings come from the same model and carry the same messages.

This is the same arrangement Osprey uses for external emitters ([TARGET-EXTERNAL-EMITTER](https://github.com/Nimblesite/osprey/blob/main/docs/specs/compiler/Targets.md)).

### Version [PROTOCOL-VERSION]

The model has one integer version. Every plugin states the version it was generated from in its `Describe` reply. A mismatch is refused with a message naming both versions; nothing is guessed.

### Failure [PROTOCOL-FAILURE]

A plugin that exits, writes a malformed frame or misses a deadline is restarted once. A second failure ends the run with the plugin's name and its captured log. Neither produces a verdict.

## Configuration [CONFIG-FILE]

`mutantkit.toml` at the project root. Every key has a default from the runner or the generator, so a common project needs only two lines.

```toml
[project]
runner = "dart-test"          # or flutter-test, osprey-test, command
include = ["lib/**/*.dart"]

[generators]
dart = {}

[run]
jobs = 4
threshold = 80
```

### Presets [CONFIG-PRESET]

A preset is a named, versioned configuration shipped by a package: `mutantkit --preset dart` is the three tables above. dart_mutant is, in the end, a preset and a name ([MIGRATE-DART-MUTANT]).

## Command line [CLI-COMMANDS]

| Command | Does |
| --- | --- |
| `mutantkit run` | The whole pipeline |
| `mutantkit list` | Steps 1 and 2 only: print the mutants, run nothing |
| `mutantkit report` | Rebuild reports from a run folder |
| `mutantkit plugins` | Show each plugin's `Describe` reply |

### Exit codes [CLI-EXIT]

| Code | Meaning |
| --- | --- |
| 0 | Ran, and the score met the threshold |
| 1 | Ran, and the score is below the threshold or the ratchet |
| 2 | Could not run: bad configuration, red baseline, plugin failure, too many `RuntimeError` or `CompileError` |

## Conformance [CONFORM-SUITE]

MutantKit ships the run that checks a plugin from outside. A plugin is conformant when it passes.

- **Generator:** over a corpus in its language, every mutant's `original` matches its span; every mutant parses; no two mutants are the same edit; two runs give identical output; arid and suppression rules fire where the corpus says; each `core/` operator makes exactly the edit its definition says.
- **Runner:** over fixture projects, a green project is `Passed`; a project with one failing test is `Failed` naming it; a project that does not compile is `BuildFailed`; a hanging test is killed at its deadline with no process left; the workspace is the only folder written.
- **End to end:** fixture projects with a known set of surviving mutants. The run must report exactly that set, and an oracle that splices each mutant into a copy and runs the tests without the engine ([scripts/conform-oracle.py](../../scripts/conform-oracle.py)) proves the set in CI. This is dart_mutant's rule that its tests "must actually test tests", made a contract for every language.

## Proofs [PROOF-ENGINE]

Formal verification comes first. A rule about a verdict, a score, a deadline or a splice is stated as a [proof](https://www.ospreylang.dev/docs/proofs/formal-verification/) or as a compiler [guarantee](https://www.ospreylang.dev/docs/guarantees/) (`@bound` on a parameter, `@requires` and `@ensures` on an effect) wherever either can state it; a test is the fallback, not the choice. The proved share only goes up. Where the released compiler cannot check a statement yet, the gap is an Osprey issue in [DEPEND-OSPREY] and an end-to-end test pins the same property until it ships.

The theorems are in `proofs/`, checked by the pinned Lean in CI (`make _proofs`), and the gate is itself tested: a false theorem must be refused. Today they prove the formulas, mirrored from the code line for line; nothing yet ties them to the compiled Osprey ([osprey#775](https://github.com/Nimblesite/osprey/issues/775)), so each also has an end-to-end test. Proved so far: the score, the outcome to status rule, the deadline (never 0, never under the baseline, never falling, never wrapping within the argument limits), the load rule, the splice round-trip, strictly advancing copy file times, workspace drift detection, HTML escaping safety, and complete mutant-line placement. Not yet: test selection.

- **Splice.** Applying a mutant changes exactly the bytes of its span, and writing the original back restores the file byte for byte.
- **Score.** The arithmetic of [SCORE-DEFINITION]: the four counted statuses partition the valid mutants, both scores are within 0 and 100, and neither moves when an uncounted status is added.
- **Mutant lifecycle.** A mutant reaches exactly one final status, and a tooling failure can never reach `Killed`.
- **Deadline.** A mutant's deadline is at least 1 ms, at least its baseline when the factor is 100% or more, and never falls when the baseline rises ([RUNNER-TIMEOUT]).
- **Load.** A verdict slowness can produce is never final unless it was reached alone ([EXEC-LOAD]).
- **Selection.** The tests chosen for a mutant are exactly those whose coverage includes its line.

## Migration [MIGRATE-DART-MUTANT]

dart_mutant today is 5,100 lines of Rust that parse Dart, generate mutants, run `dart test`, and write reports. After the move:

| dart_mutant today | Goes to |
| --- | --- |
| `parser/`, `mutators/` (a tree-sitter walk, Dart operators) | Replaced, not carried: a Dart generator in dart_mutant on the Dart SDK's analyzer, so an operator applies only where Dart's types allow it ([GENERATOR-PARSER]). The operator list is kept, each under a stable id |
| `mutation/` (the `Mutation` type, operator enum, sampling) | The model; sampling becomes [SCHED-SAMPLE] |
| `runner/` (in-place edit, per-file locks, `dart test`) | The engine's workspaces and the `dart-test` runner |
| `report/` (HTML, Stryker JSON, AI markdown) | The reporters |
| `ai/` | A learned generator ([GENERATOR-LEARNED]) |
| `cli/`, the name, the website, Homebrew and Scoop | Stay: dart_mutant is the `dart` preset under its own name |

dart_mutant is a starting point, not the exemplar. The design comes from [the research](research.md) and the tools it surveys; dart_mutant is read first so that nothing its users rely on is lost, and each thing it does is kept only where the research supports it. Where MutantKit differs, the reason is written here (dart_mutant parses with a community grammar that has no types, MutantKit generators use the language's own front end, [GENERATOR-PARSER]; dart_mutant edits files in place, MutantKit never does; dart_mutant counts any non-zero exit of `dart test` as a kill, so a mutant that does not compile is one; MutantKit builds first, [RUNNER-OUTCOME]; dart_mutant keeps a timeout reached under parallel load, MutantKit judges it again alone, [EXEC-LOAD]). Every dart_mutant flag keeps working or is rejected with the flag that replaces it. Its end-to-end fixtures become conformance fixtures, and must give the same survivors before and after.

### Dart on Osprey [MIGRATE-DART-OSPREY]

`dart_mutant --runner osprey-test` (or `runner = "osprey-test"` in the configuration) mutation tests a Dart-flavor Osprey project: same generator, same reports, tests run by `osprey test`. Nothing else changes, because of [ARCH-AXES].

### Osprey [MIGRATE-OSPREY]

Osprey's own mutation testing is the `osprey` preset: the Osprey generator ([GENERATOR-OSPREY]) and the `osprey-test` runner, run as `osprey mutate` from the toolchain. It replaces the hand-written single-edit negative controls where a generated mutant says the same thing, and gives every Osprey package a mutation score beside its coverage.

## Requirements on Osprey [DEPEND-OSPREY]

What the engine needs from the released compiler and runtime. Each gap is an issue on Osprey before it is a workaround here.

| Need | State |
| --- | --- |
| Kill a process tree at a deadline | Partial in 0.47.0: `killProcess` ([osprey#765](https://github.com/Nimblesite/osprey/issues/765)) kills a `spawnProcess` child's process group, but `spawnProcess` runs a shell string with no `argv`/`cwd` ([osprey#786](https://github.com/Nimblesite/osprey/issues/786)) and misses `setsid()` descendants ([osprey#787](https://github.com/Nimblesite/osprey/issues/787)). Kept behind `mutantkit-exec` ([RUNNER-COMMAND-EXEC]) |
| Children die with a killed parent | Partial in 0.47.0: [osprey#770](https://github.com/Nimblesite/osprey/issues/770) kills direct children and same-group grandchildren on `SIGKILL`, but misses descendants in a new session or process group ([osprey#787](https://github.com/Nimblesite/osprey/issues/787)). Kept behind `mutantkit-exec` ([RUNNER-COMMAND-EXEC]) |
| Killable non-shell `argv`+`cwd` with file/null stdio and no pipe hang | Missing in 0.47.0: `runArgv` blocks with no kill handle, offers no `--stdin` file / exclusive `--stdout` file / `/dev/null` stdio, and hangs on EOF if a new-session grandchild inherits its capture pipes ([osprey#786](https://github.com/Nimblesite/osprey/issues/786)). Worked around by `mutantkit-exec` ([RUNNER-COMMAND-EXEC]) |
| Kill descendants across sessions / process groups | Missing in 0.47.0: both `killProcess` and parent-death cleanup only signal `-pgid`, leaving `setsid()` / `setpgid(0, 0)` grandchildren alive ([osprey#787](https://github.com/Nimblesite/osprey/issues/787)). Worked around by `mutantkit-exec` ([RUNNER-COMMAND-EXEC]) |
| Distinguish exit code, signal number, and timeout kill | Missing in 0.47.0: `awaitProcess` returns `-1` for all signal deaths (`SIGSEGV`, `SIGABRT`, `SIGKILL`) and `killProcess`, while `runStatus` collides `128 + sig` with normal exit codes ([osprey#788](https://github.com/Nimblesite/osprey/issues/788)). Worked around by `mutantkit-exec` ([RUNNER-COMMAND-EXEC]) |
| Start a process from an argument list, in a folder, capturing output | Present (`runArgv`) |
| Call a C library in process: several parameters, structs by value, memory behind a pointer ([GENERATOR-PARSER], rank 1) | [osprey#795](https://github.com/Nimblesite/osprey/issues/795), [#796](https://github.com/Nimblesite/osprey/issues/796), [#798](https://github.com/Nimblesite/osprey/issues/798) |
| Many child processes at once, from fibers | Present. Measured on 0.46.2: 16 fibers, ten minutes, 486,921 `runArgv` runs all correct, open handles flat, no child left |
| Copy a directory tree | No builtin; written here over `listDir` and the byte file functions. Measured on 0.46.2: 10,000 files in 1.83 s against 1.96 s for `cp -R` |
| SHA-256 | Missing from the standard library: [osprey#771](https://github.com/Nimblesite/osprey/issues/771) |
| Tell a symlink from the file it points to | Missing: `listDir`, `kindOf` and the file functions follow links ([osprey#493](https://github.com/Nimblesite/osprey/issues/493) item 1). Worked around by listing the project's links with the system's `find`: a source file that is a link is refused before it is read, and the workspace copy makes every link a link again with `cp -P`, never reading through it ([SAFETY-INPUT]) |
| Read `mutantkit.toml` | Missing: no TOML decoder in the standard library ([osprey#774](https://github.com/Nimblesite/osprey/issues/774)). Blocks [CONFIG-FILE]; `mutantkit list` takes arguments until it ships |
| Prove a package's own functions | Missing: `osprey prove check` is not built, so no theorem can name MutantKit code ([osprey#775](https://github.com/Nimblesite/osprey/issues/775)). Until it ships the theorems of [PROOF-ENGINE] are proved in Lean about a mirror of the code (`proofs/`), and the end-to-end tests pin the same properties on the code itself |
| Ranges the compiler checks (`types=bounded`, `@bound`, `@requires`, `@ensures`) | Documented, still not enforced on 0.47.0: an out-of-range call compiles (`--check --warnings-as-errors`, `--analyse`) and runs in both `.osp` and `.ospml` ([osprey#781](https://github.com/Nimblesite/osprey/issues/781)). Blocks the guarantees of [PROOF-ENGINE]; no annotation is written until it is checked, because an unchecked one reads as a guarantee and is not |
| A canonical path, and a file's mode set | Still missing on 0.47.0: `realPath` and `setFileMode` are undefined (`fileMode` reads only) ([osprey#777](https://github.com/Nimblesite/osprey/issues/777)). Worked around by running the system's `realpath` for the run folder check ([SAFETY-SOURCE-UNTOUCHED]) and `cp -Pp` on the copy ([EXEC-WORKSPACE]) |
| Read and set a file's modification time | Still missing on 0.47.0: `fileMtime` and `setFileMtime` are undefined ([osprey#782](https://github.com/Nimblesite/osprey/issues/782)). Worked around by `cp -Pp` when copying and `stat` + `touch -d` to advance every mutant write and restore past any previous second ([EXEC-WORKSPACE]) |
| Unicode NFC normalization for file paths | Missing: no `normalizeNfc` in the standard library ([osprey#785](https://github.com/Nimblesite/osprey/issues/785)). Worked around by calling core `perl` (`Unicode::Normalize`) only when a non-ASCII reply path does not exact-match a discovered file ([SAFETY-INPUT]) |
| Append to a file | Still missing on 0.47.0: `appendFile` is undefined ([osprey#778](https://github.com/Nimblesite/osprey/issues/778)). Until it ships the events file is rewritten whole for every event ([REPORT-EVENTS]): slow on a long run, and a kill during a rewrite can cut the file short, which `mutantkit report` then refuses or calls unfinished, never a pass ([SCORE-HONEST]) |
| Logical CPU core count | Still missing on 0.47.0: `cpuCount` is undefined ([osprey#780](https://github.com/Nimblesite/osprey/issues/780)). Worked around by reading `NUMBER_OF_PROCESSORS` on Windows or running `getconf _NPROCESSORS_ONLN` on POSIX to default `--jobs` to half the cores ([EXEC-WORKERS]) |
| A named function passed where a generic closure is expected | `osprey test` refuses what the type-check accepts ([osprey#773](https://github.com/Nimblesite/osprey/issues/773)); the engine wraps such a function in a lambda |
| Per-test coverage from `osprey test` | Missing: per suite only ([osprey#772](https://github.com/Nimblesite/osprey/issues/772)). `osprey-test` runs one filtered pass per case until it exists |
| Exact AST spans across all nodes and flavors in `--ast-json` | Missing on 0.47.0: `Unary`, literals, `Match`, `Call` and member nodes have no `position`; statement/declaration nodes have start-only `position`; `--flavor python`/`typescript` report `Binary.position` at the left operand instead of the operator; `--flavor dart` lowers integer `+`/`-`/`*`/`~/` to position-less `Call` nodes and injects `dart_core` ([osprey#790](https://github.com/Nimblesite/osprey/issues/790)). `mutantkit-ospreyast` advertises only `osprey` and `osprey-ml` (refusing unadvertised flavors) until it ships |
| Osprey types and tdbin codecs generated from typeDiagram | Types: typediagram-core 0.14.0 emits Osprey ML (`generateOspreyModule`), not yet offered by the CLI. Codec: missing. Both asked in [typeDiagram#96](https://github.com/Nimblesite/typeDiagram/issues/96); program plugins use `--protocol json` until the codec lands |

### Pin and packages [DEPEND-OSPREY-PIN]

The compiler is pinned in one place, [scripts/pins](../../scripts/pins), with every other pinned tool: one released version and the SHA-256 of each platform's archive on its GitHub release. Everything that installs Osprey reads it and refuses an archive whose digest differs; a bump changes that file and nothing else.

MutantKit publishes to the Osprey registry under its own organization, `@mutantkit`, enrolled before the first publish. Each package lives in `src/osprey/packages/<leaf>`: `@mutantkit/model` (the types and codecs generated from the model, [MODEL-SOURCE]) and `@mutantkit/engine` (the engine, its linked plugins and the `mutantkit` command). A plugin written by someone else is its own package in its own organization.
