# The MutantKit contract: every value that crosses between the engine, a generator, a runner and a reporter.
# Implements [MODEL-SOURCE]. This file is the only definition of these types; the Osprey code and the
# tdbin wire messages are generated from it and never edited by hand. Nothing here names a programming language
# or a test tool: those are strings a plugin declares.
#
# tdbin frames a variant that is bare or carries one value, so a variant with a payload is written `Name { _0: T }`
# and the comment above it says what the value is. `typediagram verify` checks it in `make _lint`.
#
# Model version: 3
# [PROTOCOL-VERSION] The one integer version, generated into every language. Bump it with any change below.
typeDiagram

# ── Source ───────────────────────────────────────────────────────────────────────────────────────────────────────

# A half-open byte range of one file, with the line and column of both ends for people. [MODEL-SPAN]
type Span {
    # Offset of the first byte replaced.
    startByte: Int
    # Offset one past the last byte replaced. Equal to startByte for an insertion.
    endByte: Int
    # 1-based line of startByte.
    startLine: Int
    # 1-based column of startByte, in Unicode scalar values.
    startColumn: Int
    endLine: Int
    endColumn: Int
}

# One source file as the engine read it. [MODEL-SOURCE-FILE]
type SourceFile {
    # Path under the project root, with `/` separators on every host.
    path: String
    # SHA-256 of the bytes, lower-case hex. A generator that read other bytes is refused.
    contentHash: String
    # The language a generator claimed it as (`dart`, `osprey`, `python`...).
    language: String
}

# ── Operators and mutants ────────────────────────────────────────────────────────────────────────────────────────

# What an operator does, in the vocabulary every language shares. [MODEL-OPERATOR-CLASS]
union OperatorClass {
    Arithmetic {}
    Relational {}
    Logical {}
    Unary {}
    Assignment {}
    Bitwise {}
    Literal {}
    Conditional {}
    StatementDeletion {}
    CallDeletion {}
    ReturnValue {}
    # A fault only this language can have; the value names the area: null-safety, async, pattern matching, effects.
    LanguageSpecific { _0: String }
    # Proposed by a model or a mined bug-fix pattern, not by a fixed rule; the value names where it came from.
    Learned { _0: String }
}

# One mutation operator a generator offers. [MODEL-OPERATOR]
type Operator {
    # Namespaced and stable for ever: `core/relational.boundary`, `dart/null.coalesce-left`.
    id: String
    category: OperatorClass
    # The name the mutation-testing-elements report shows (`ConditionalExpression`, `EqualityOperator`...).
    reportName: String
    # One sentence for people: what fault this stands for.
    summary: String
    # True when the operator is in the default set. [OPERATOR-DEFAULT-SET]
    inDefaultSet: Bool
}

# One syntactic change to one file. First-order: exactly one edit. [MODEL-MUTANT]
type Mutant {
    # [MODEL-MUTANT-ID]: stable while the edit and the code around it are unchanged, whatever lines move.
    id: String
    file: String
    span: Span
    # The bytes at span in the unmutated file. The engine checks them before it applies anything.
    original: String
    replacement: String
    operatorId: String
    # Which generator proposed it.
    generator: String
    # One line for people: `a < b` becomes `a <= b`.
    description: String
    # 0.0 to 1.0, only from a Learned operator.
    confidence: Option<Float>
}

# Why a mutant is not run. [MODEL-SKIP]
union SkipReason {
    # The enclosing code is not worth a test: logging, tracing, generated code. The value is the rule. [FILTER-ARID]
    Arid { _0: String }
    # A comment or the suppression file names it. A reason is mandatory. [FILTER-SUPPRESS]
    Suppressed { _0: Suppression }
    # Outside the changed lines of a diff-scoped run. [SCOPE-DIFF]
    OutOfScope {}
    # Dropped by sampling; the value is the seed that dropped it. [SCHED-SAMPLE]
    Sampled { _0: Seed }
    # Compiles to the same artifact as the original (None), or as the mutant with this id. [EQUIV-TCE]
    Equivalent { _0: Twin }
}

# The mutant another one compiles identically to; None means the original program. [EQUIV-TCE]
type Twin {
    mutantId: Option<String>
}

# The seed of a sampled run. [SCHED-SAMPLE]
type Seed {
    value: Int
}

# Who suppressed a mutant and why.
type Suppression {
    reason: String
    # `comment` or the path of the suppression file.
    by: String
}

# ── Tests ────────────────────────────────────────────────────────────────────────────────────────────────────────

# A set of tests, by TestCase id.
type TestIds {
    ids: List<String>
}

# One test case as the runner names it. [MODEL-TEST]
type TestCase {
    # Whatever the runner needs to run this test alone.
    id: String
    name: String
    file: Option<String>
    # Wall time in the baseline run, milliseconds.
    baselineMillis: Int
}

# Which tests reach which lines, measured on unmutated code. [MODEL-COVERAGE]
type Coverage {
    # A line no test reaches has no entry.
    lines: List<LineCoverage>
}

type LineCoverage {
    file: String
    line: Int
    # Empty when the runner measures lines but cannot tell tests apart. [RUNNER-CAP-PERTEST]
    testIds: List<String>
}

# The unmutated project, built and tested once. [MODEL-BASELINE]
type Baseline {
    tests: List<TestCase>
    coverage: Option<Coverage>
    buildMillis: Int
    testMillis: Int
    # Hash of the built artifact, when the runner can produce one. [EQUIV-TCE]
    artifactHash: Option<String>
}

# ── Outcomes ─────────────────────────────────────────────────────────────────────────────────────────────────────

# The verdict on one mutant. Names follow mutation-testing-elements. [MODEL-STATUS]
union Status {
    # At least one test failed; the value lists the tests that did, when the runner can tell.
    Killed { _0: TestIds }
    # Every test that reached it passed; the value lists the tests that ran.
    Survived { _0: TestIds }
    # No test reaches the mutated line, so nothing was run.
    NoCoverage {}
    # The mutant ran past its deadline, in milliseconds, and its process tree was killed. [RUNNER-TIMEOUT]
    Timeout { _0: Deadline }
    # A proof no longer checks on the mutant and nothing showed its statement false, or the check ran out of time; the
    # value says which. Not detected, not survived and not in the score. [PROVER-UNDECIDED]
    Undecided { _0: String }
    # The mutated project does not build. Not a kill and not in the score. [SCORE-INVALID]
    CompileError { _0: String }
    # The runner itself failed: a crash, no room on disk, a lost plugin. Never counted as a kill.
    RuntimeError { _0: String }
    # Not run, and why.
    Ignored { _0: SkipReason }
}

# A time limit. [RUNNER-TIMEOUT]
type Deadline {
    millis: Int
}

# One mutant and what happened to it. [MODEL-RESULT]
type MutantResult {
    mutant: Mutant
    status: Status
    durationMillis: Int
    # True when the verdict was reused from the cache. [INCR-CACHE]
    cached: Bool
}

# Totals, derived only by [SCORE-DEFINITION]; no plugin sends them.
type Score {
    killed: Int
    timeout: Int
    survived: Int
    noCoverage: Int
    # Outside both scores. [PROVER-UNDECIDED]
    undecided: Int
    compileErrors: Int
    runtimeErrors: Int
    ignored: Int
    # 100 * (killed + timeout) / (killed + timeout + survived + noCoverage); absent when that is 0.
    mutationScore: Option<Float>
    # 100 * (killed + timeout) / (killed + timeout + survived); absent when that is 0.
    coveredScore: Option<Float>
}

# ── Plugins ──────────────────────────────────────────────────────────────────────────────────────────────────────

# What a generator can do. [GENERATOR-CAPS]
type GeneratorInfo {
    name: String
    version: String
    # The model version it was generated from. A mismatch is refused. [PROTOCOL-VERSION]
    modelVersion: Int
    languages: List<String>
    # File suffixes it claims, with the dot.
    suffixes: List<String>
    operators: List<Operator>
    # True when it can weave every mutant of a file into one switched source. [EXEC-SCHEMATA]
    schemata: Bool
}

# What a runner can do. [RUNNER-CAPS]
type RunnerInfo {
    name: String
    version: String
    modelVersion: Int
    # Coverage that says which test reached each line. [RUNNER-CAP-PERTEST]
    perTestCoverage: Bool
    # Can run a chosen subset of tests. [RUNNER-CAP-SELECT]
    testSelection: Bool
    # Reports which test failed, not only that one did.
    testAttribution: Bool
    # Can hash the built artifact. [EQUIV-TCE]
    artifactHash: Bool
    # Tells a build failure from a test failure.
    distinguishesBuild: Bool
}

# A copy of the project one worker owns. The user's tree is never one. [SAFETY-SOURCE-UNTOUCHED]
type Workspace {
    root: String
    worker: Int
}

# What a runner reports for one mutant, before the engine turns it into a Status. [RUNNER-OUTCOME]
union RunOutcome {
    # The ids of the tests that ran, all green.
    Passed { _0: TestIds }
    # The ids of the tests that failed; empty when the runner cannot tell which.
    Failed { _0: TestIds }
    # A verifier's check did not pass and nothing showed a statement false; the value says why. [PROVER-OUTCOME]
    Inconclusive { _0: String }
    BuildFailed { _0: String }
    Crashed { _0: String }
}

# The exit status of a command that ran to its end. [RUNNER-COMMAND-EXEC]
type ExitCode {
    code: Int
}

# How one command ended, reported by the engine's process execution contract. [RUNNER-COMMAND-EXEC]
union CommandEnd {
    Exited { _0: ExitCode }
    # Past its deadline in milliseconds; the runtime killed its whole process tree.
    TimedOut { _0: Deadline }
    # It never ran or never finished on its own: it could not start, a signal killed it, or the engine died.
    Died { _0: String }
}

# ── Messages: engine to plugin, one reply each. [PROTOCOL-MESSAGES] ──────────────────────────────────────────────

union GeneratorRequest {
    DescribeGenerator {}
    # Every mutant of these files, restricted to these operators.
    Generate { _0: GenerateJob }
    # One switched source per file, each mutant guarded by its index. [EXEC-SCHEMATA]
    Weave { _0: WeaveJob }
    StopGenerator {}
}

union GeneratorReply {
    GeneratorDescribed { _0: GeneratorInfo }
    Generated { _0: Generation }
    Woven { _0: WovenFile }
    GeneratorRefused { _0: String }
}

type GenerateJob {
    root: String
    files: List<SourceFile>
    operatorIds: List<String>
}

type WeaveJob {
    root: String
    file: SourceFile
    mutantIds: List<String>
}

type Generation {
    mutants: List<Mutant>
    skipped: List<Skipped>
}

type WovenFile {
    file: String
    content: String
    # The environment variable whose value selects the active mutant; unset runs the original.
    switchVariable: String
}

type Skipped {
    mutant: Mutant
    reason: SkipReason
}

union RunnerRequest {
    DescribeRunner {}
    # Build and test the unmutated workspace.
    RunBaseline { _0: Workspace }
    # Build and test a workspace the engine has already mutated. An empty testIds means every test.
    RunMutant { _0: MutantJob }
    StopRunner {}
}

union RunnerReply {
    RunnerDescribed { _0: RunnerInfo }
    BaselineDone { _0: Baseline }
    BaselineRed { _0: RedBaseline }
    RunDone { _0: RunOutcome }
    RunnerRefused { _0: String }
}

type MutantJob {
    workspace: Workspace
    mutantId: String
    testIds: List<String>
    deadlineMillis: Int
}

type RedBaseline {
    failedTestIds: List<String>
    output: String
}

# What the engine tells a reporter, in order. [REPORT-EVENTS]
union Event {
    RunStarted { _0: RunStart }
    BaselineFinished { _0: Baseline }
    MutantsListed { _0: Listing }
    MutantFinished { _0: MutantResult }
    RunFinished { _0: RunEnd }
}

type RunStart {
    root: String
    generators: List<GeneratorInfo>
    runner: RunnerInfo
}

# The mutants generated and the files they are in, so a report can show each file's source. [REPORT-ELEMENTS]
type Listing {
    total: Int
    toRun: Int
    files: List<SourceFile>
}

type RunEnd {
    score: Score
    wallMillis: Int
}
