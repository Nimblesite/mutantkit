# Proofs

How MutantKit puts proofs to the same question it puts to tests. The reasons are in [the research](research.md#proofs-as-checks-research-proofs), cited by key.

## Why MutantKit exists [PROVER-PURPOSE]

**MutantKit exists to stop fake proofs.** A proof checker says a proof establishes its statement. It does not say the statement constrains the code ([Ammanamanchi2026]). So a proof can be accepted, signed and counted while it enforces nothing: `x = x`, a statement about a copy of the code, a statement true of any function. Reading proofs does not catch these, and neither does the checker.

One question does: **break the code, and does the proof fail?** A proof that survives every break is fake, whatever its statement looks like. MutantKit asks that question mechanically, for every proof, on every run, and fails the run on the answer. No person and no agent gets to say a proof is real.

Three rules follow, and everything below serves them.

1. **A statement that says nothing stops the run, before anything else** ([PROVER-EMPTY]). `x = x` never reaches a score.
2. **Only a counterexample kills** ([PROVER-OUTCOME]). A proof script that stops working shows nothing about the statement, so it is never a kill.
3. **A proof that catches nothing fails the run** ([PROVER-SILENT]), by name.

Tests get the same question. It is why mutation testing exists at all ([DeMillo1978]); the proofs are why this framework does.

## Tests and proofs are both checks [PROVER-CHECKS]

A **check** is anything that should notice a wrong version of the code: a test, or a proof. One list of mutants is put to both ([Groce2018b]), because they cover different code ([Philipp2026]) and each can pass vacuously ([Chockler2003], [Ball2008]).

A runner for proofs is a **verifier**. It plugs in as any runner does ([RUNNER-CONTRACT]) and nothing in the engine names a prover.

```mermaid
flowchart TD
  base[Baseline: every proof checks] --> empty{Does a statement still hold with the code taken away?}
  empty -- yes --> stop[Run refused: the statement says nothing]
  empty -- no --> mutant[One mutant of the code]
  mutant --> check{Do the proofs still check?}
  check -- yes --> survived[Survived]
  check -- no --> refute{Is there an input that makes a statement false?}
  refute -- yes --> killed[Killed, with the input]
  refute -- no, or out of time --> undecided[Undecided]
```

## A statement that says nothing [PROVER-EMPTY]

Before the first mutant, the verifier takes the code under test away and checks every statement again. A statement that still holds is true of any code, so no mutant can ever make it false: `True`, `x = x`, `f x = f x`, a statement about a copy. The run is refused, the statement is named, and the exit code is the one a red baseline gives ([EXEC-PIPELINE], [CLI-EXIT]). No score is printed, because a score that counts such a proof is wrong.

This is a refusal and never a pass mark: probes of this kind are almost always right when they fire and find few of the bad statements ([Che2026]). Passing it proves nothing about a statement.

## What a verifier reports [PROVER-OUTCOME]

| The proofs on the mutant | Outcome | Status |
| --- | --- | --- |
| Still check | `Passed` | `Survived` |
| Do not check, and an input makes a statement false | `Failed`, with the input | `Killed` |
| Do not check, and nothing was found; or the deadline passed | `Undecided` | `Undecided` |
| The mutant does not build | `BuildFailed` | `CompileError` |

A mutant is killed by a proof only when the statement is shown false on the mutant. A proof that merely stops checking is not a kill: proof scripts fail on changes that keep every property ([Celik2019]), and a verifier that could not finish a check has raised a score for an empty specification ([Misu2026]). Counting those is how a tool passes a fake proof with full marks ([RESEARCH-PROOF-TOOLS]).

### Undecided [PROVER-UNDECIDED]

`Undecided` is a status of its own. It is not detected and not survived, it is outside both scores ([SCORE-DEFINITION]), and the report shows its count beside them, as [Amaral2026] reports mutants that time out. It is never folded into `RuntimeError`: nothing in the tooling failed.

### Deadline [PROVER-DEADLINE]

A test that runs past its deadline counts as detected ([RUNNER-TIMEOUT]). A proof check that runs past its deadline is `Undecided`: a prover that ran out of time has said nothing ([Amaral2026]).

## A proof that catches nothing [PROVER-SILENT]

A proof is **silent** when mutants reached the code its statement names and it killed none of them. The run fails and names it. This needs the verifier to say which proof was refuted, so it requires test attribution ([RUNNER-CAPS]).

## Mutants made together [PROVER-JOINT]

Some statements hold for any single change and fail for none together. `decode (encode x) = x` survives when both functions are replaced by ones that do nothing. So a verifier run also makes every function a statement names useless at once: each returns a constant, or hands back its argument. These are higher-order mutants ([Jia2009]), kept apart from the first-order ones in the report and the score ([MODEL-MUTANT]).

## Equivalent mutants [PROVER-EQUIVALENT]

A surviving mutant may never change an answer ([Amaral2026]), and no tool can decide that in general ([Budd1982]). A prover can sometimes prove it. A machine-checked proof that the mutant and the original agree on every input is a verdict, and the mutant is `Ignored` as equivalent with the proof's path ([FILTER-EQUIV-RULES]). Anything less stays advice ([EQUIV-ADVICE]).

## Mutating the statement [PROVER-STATEMENT]

The other direction keeps the code and changes the statement ([Groce2018b], IronSpec in [RESEARCH-PROOF-TOOLS]): drop a hypothesis, strengthen the conclusion. A stronger statement the same proof still establishes points at behaviour the original left open. It is a second generator over the same engine, reported apart. It does not replace mutating the code: alone it flagged none of fifteen proofs that say nothing ([RESEARCH-PROOF-TOOLS]).

## Report [PROVER-REPORT]

Each mutant is caught by a test, by a proof, by both or by neither. Tests and proofs get a score each ([LeCong2025]); they are never added or averaged. The share of `Undecided` is printed beside the proof score, and a run where it is too large to trust the score fails, as with mutants that do not compile ([SCORE-HONEST]).

## The command runner [PROVER-COMMAND]

The `command` runner ([RUNNER-COMMAND]) takes two more commands. Both are optional; with neither it behaves as before.

| Flag | Runs | Exit 0 means | Otherwise |
| --- | --- | --- | --- |
| `--refute <argv>` | On a mutant whose `--test` command failed | A statement is false on this mutant: `Killed` | `Undecided` |
| `--empty-check <argv>` | Once, on the unmutated copy, after a green baseline | Every statement says something | The run is refused ([PROVER-EMPTY]); its output is saved as `baseline-empty-check.log` |

With `--refute`, the `--test` command is a proof check: a non-zero exit is no longer a kill by itself, and a deadline is `Undecided` ([PROVER-DEADLINE]).

## What mutation cannot find [PROVER-MIRROR]

A proof that repeats the code is killed by every mutant and scores full marks. Nothing here detects it, and nothing in the research does. MutantKit says so in every proof report instead of implying otherwise.
