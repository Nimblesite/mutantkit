# Proofs and tests that cannot fail

Why MutantKit exists, and how it puts proofs to the same question it puts to tests. The reasons are in [the research](research.md#proofs-as-checks-research-proofs), cited by key.

## Why MutantKit exists [PROVER-PURPOSE]

**MutantKit exists to stop fake proofs and tests that cannot fail.** Both are checks that pass while they enforce nothing.

- A proof checker says a proof establishes its statement. It does not say the statement constrains the code ([Ammanamanchi2026]). So a proof is accepted, signed and counted while it says `x = x`, speaks of a copy of the code, or is true of any function.
- A test runner says a test passed. It does not say the test could have failed. So a test is green, and counted in coverage, while it asserts `true`, swallows the error, or compares the code with itself ([Ball2008]).

Reading them does not catch these, and neither does the tool that runs them: 22.7% of specifications a verifier accepted had no postcondition at all ([Misu2026]), and five widely used Lean benchmarks held 398 certified defects ([Ammanamanchi2026]). One question does: **break the code, and does the check fail?** A check that survives every break is a weakness in what was verified ([Groce2018b]), and for model checking it is the definition of what a specification does not cover ([Chockler2001], [Chockler2003]). MutantKit asks that question mechanically, of every proof and every test, on every run, and fails the run on the answer. No person, no agent and no model gets to say a check is real: a mechanical check catches what a judging model accepts ([Mei2026]).

Three rules follow, for proofs and tests alike, and everything below serves them.

1. **A check that cannot fail stops the run, before anything else** ([PROVER-EMPTY]; vacuity, [Kupferman2008], [Ball2008], [Che2026]). `x = x` and `expect(true)` never reach a score.
2. **Only a real failure kills** ([PROVER-OUTCOME]). For a proof that is an input that makes its statement false ([Fellner2019]); a proof script that merely stops working shows nothing ([Celik2019], [Misu2026]). For a test it is a failed assertion; a build that broke or a runner that died shows nothing ([SCORE-HONEST]).
3. **A check that catches nothing fails the run** ([PROVER-SILENT]; coverage, [Chockler2001], [Li2026]), by name.

And the proofs go first ([PROVER-FIRST]): a mutant a proof catches never reaches the tests, and a proof that fails on the untouched code stops the whole run.

Catching weak tests is why mutation testing exists ([DeMillo1978]). Holding proofs to the same question, and failing the run by name, is why this framework does.

## Tests and proofs are both checks [PROVER-CHECKS]

A **check** is anything that should notice a wrong version of the code: a test, or a proof. One list of mutants is put to both ([Groce2018b]), because they cover different code ([Philipp2026]) and each can pass vacuously ([Chockler2003], [Ball2008]).

A runner for proofs is a **verifier**. It plugs in as any runner does ([RUNNER-CONTRACT]) and nothing in the engine names a prover.

```mermaid
flowchart TD
  base[Baseline: every proof checks] --> empty{Does a statement still hold with the code taken away?}
  empty -- yes --> stop[Run refused: the statement says nothing]
  empty -- no --> mutant[One mutant of the code]
  mutant --> check{Do the proofs still check?}
  check -- no --> refute{Is there an input that makes a statement false?}
  refute -- yes --> killed[Killed by the proofs: the tests do not run]
  check -- yes --> tests{Do the tests pass?}
  refute -- no, or out of time --> tests
  tests -- no --> killedt[Killed by the tests]
  tests -- yes, and the proofs checked --> survived[Survived]
  tests -- yes, and the proofs were undecided --> undecided[Undecided]
```

## Proofs come first [PROVER-FIRST]

Each mutant meets the proofs before the tests. A mutant a proof kills is caught there and never reaches the tests: the proof is the stronger check, it speaks for every input, and running tests on a mutant already shown wrong buys nothing. Checking is the cost that limits mutation of proofs ([Jain2020]), and stopping at the first check that kills is how mutation testing is made affordable ([Zhang2013]). A mutant the proofs pass, or cannot decide, goes on to the tests.

| The proofs on the mutant | Then the tests | Status |
| --- | --- | --- |
| A statement is shown false | Do not run | `Killed`, by the proofs |
| Still check | Fail | `Killed`, by the tests |
| Still check | Pass | `Survived` |
| Undecided | Fail | `Killed`, by the tests |
| Undecided | Pass | `Undecided` |

The same order holds on the unmutated project. A proof that fails there stops the whole run: no mutant is judged, by a proof or by a test, and no score is printed ([EXEC-PIPELINE]).

## A check that cannot fail [PROVER-EMPTY]

Before the first mutant, the code under test is taken away and every check is run again. One that still passes is true of any code, so no mutant can ever make it fail. For a proof: `True`, `x = x`, `f x = f x`, a statement about a copy. For a test: `expect(true)`, a swallowed error, an expected value computed by the code under test. The run is refused, the check is named, and the exit code is the one a red baseline gives ([EXEC-PIPELINE], [CLI-EXIT]). No score is printed, because a score that counts such a check is wrong.

It is the vacuity check of model checking, carried to proofs and tests: a specification satisfied in a way that depends on nothing it was meant to constrain ([Chockler2003], [Kupferman2008]), a suite that still passes a harder specification ([Ball2008]), a Lean statement whose conclusion can be replaced by `False` ([Che2026]) or that is a tautology ([Mei2026]). Vacuity mutates the check and coverage mutates the code, and the two are dual ([Kupferman2008]): this section and [PROVER-SILENT] are two sides of one question.

This is a refusal and never a pass mark: probes of this kind are almost always right when they fire and find few of the bad statements ([Che2026]). Passing it shows nothing about a check.

## What a verifier reports [PROVER-OUTCOME]

| The proofs on the mutant | Outcome |
| --- | --- |
| Still check | `Passed` |
| Do not check, and an input makes a statement false | `Failed`, with the input |
| Do not check, and nothing was found; or the deadline passed | `Inconclusive` |
| The mutant does not build | `BuildFailed` |

A mutant is killed by a proof only when the statement is shown false on the mutant: a kill is a witness, an input on which the mutant and the original differ in a way the statement forbids ([Fellner2019]). The verifier looks for it by decision procedure or by computing the conditions under which an input kills ([Mirian2024]), then by sampling ([Claessen2000]). A proof that merely stops checking is not a kill: proof scripts fail on changes that keep every property ([Celik2019]), and a verifier that could not finish a check has raised a score for an empty specification ([Misu2026]). Counting those is how a tool passes a fake proof with full marks ([RESEARCH-PROOF-TOOLS]).

### Undecided [PROVER-UNDECIDED]

`Undecided` is a status of its own. It is not detected and not survived, it is outside both scores ([SCORE-DEFINITION]), and the report shows its count beside them, as [Amaral2026] reports mutants that time out. It is never folded into `RuntimeError`: nothing in the tooling failed.

### Deadline [PROVER-DEADLINE]

A test that runs past its deadline counts as detected ([RUNNER-TIMEOUT]). A proof check that runs past its deadline is `Undecided`: a prover that ran out of time has said nothing ([Amaral2026]).

## A check that catches nothing [PROVER-SILENT]

A proof or a test is **silent** when mutants reached the code it is about and it killed none of them. That is coverage as verification defines it: the parts of the system that can be modified without the check noticing were not relevant to its success ([Chockler2001]). One benchmark admits a Lean specification only once it rejects behaviour-changing mutants ([Li2026]). The run fails and names it. This needs the runner to say which check failed, so it requires test attribution ([RUNNER-CAPS]).

## Mutants made together [PROVER-JOINT]

Some statements survive only when several functions change together. `decode (encode x) = x` survives when both functions are replaced by ones that do nothing. So a verifier run also makes every function a statement names useless at once: each returns a constant, or hands back its argument. These are higher-order mutants ([Jia2009]), kept apart from the first-order ones in the report and the score ([MODEL-MUTANT]).

## Equivalent mutants [PROVER-EQUIVALENT]

A surviving mutant may never change an answer ([Amaral2026]), and no tool can decide that in general ([Budd1982]). A prover can sometimes prove it. A machine-checked proof that the mutant and the original agree on every input is a verdict, and the mutant is `Ignored` as equivalent with the proof's path ([FILTER-EQUIV-RULES]). Anything less stays advice ([EQUIV-ADVICE]).

## Mutating the statement [PROVER-STATEMENT]

The other direction keeps the code and changes the statement ([Groce2018b], IronSpec in [RESEARCH-PROOF-TOOLS]): drop a hypothesis, strengthen the conclusion. A stronger statement the same proof still establishes points at behaviour the original left open. It is a second generator over the same engine, reported apart. It does not replace mutating the code: alone it flagged none of fifteen proofs that say nothing ([RESEARCH-PROOF-TOOLS]).

## Report [PROVER-REPORT]

Each mutant is caught by a proof, caught by a test, undecided or caught by neither. Proofs and tests get a score each ([LeCong2025]); they are never added or averaged. The share of `Undecided` is printed beside the proof score, and a run where it is too large to trust the score fails, as with mutants that do not compile ([SCORE-HONEST]).

## The command runner [PROVER-COMMAND]

**Design, not built.** Every item is open in the [plan](../plans/proofs.md); today the `command` runner has `--build` and `--test` only.

The `command` runner ([RUNNER-COMMAND]) will take three more commands, all optional. With none it behaves as it does today.

`--build <argv> [--prove <argv> [--refute <argv>]] --test <argv> [--empty-check <argv>]`

| Flag | Runs | Exit 0 means | Otherwise |
| --- | --- | --- | --- |
| `--prove <argv>` | On every mutant, after the build and before the tests ([PROVER-FIRST]) | The proofs still check: on to the tests | The refute command decides |
| `--refute <argv>` | On a mutant whose `--prove` command failed | A statement is false on this mutant: `Killed`, and the tests do not run | Undecided: on to the tests |
| `--empty-check <argv>` | Once, on the unmutated copy, after a green baseline | Every proof and test can fail | The run is refused ([PROVER-EMPTY]); its output is saved as `baseline-empty-check.log` |

A failed `--prove` command is never a kill by itself: without `--refute` it is always undecided. A proof check past its deadline is undecided ([PROVER-DEADLINE]). The refute command has a minute unless `--refute-deadline <ms>` says otherwise. A mutant the proofs kill is reported as killed by `proofs`.

`--empty-check` needs neither of the others, so it guards a plain test suite as it guards proofs. An empty check that runs out of time or cannot start refuses the run too: nothing passes by default.

## Mutants add and remove, not only replace [PROVER-KINDS]

Proofs meet all three kinds of mutant ([OPERATOR-KINDS]): a construct replaced, a construct removed, a construct added. A proof that only ever meets `+` turned into `-` has been asked a third of the question. Removal asks whether the proof needs the code at all: delete a guard, a branch or a statement, and a proof that still checks never spoke about it ([Celik2019], [Amaral2026], [Chockler2001]). Addition asks whether the proof pins the value: negate it, offset it or tighten a condition, and a proof that still checks only fixed its shape ([Offutt1996]).

The report gives each proof's kills by kind ([PROVER-REPORT]). A proof that kills no removal, or no addition, where such mutants reached its code, is named beside the silent ones ([PROVER-SILENT]).

## What mutation cannot find [PROVER-MIRROR]

A proof that repeats the code is killed by every mutant and scores full marks. Nothing here detects it, and nothing in the research does: the probes that exist find 5 to 8% of unfaithful statements ([Che2026]), and a mutation score ranks specifications without saying what is wrong with one ([Misu2026]). MutantKit says so in every proof report instead of implying otherwise.
