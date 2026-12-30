# Proofs plan

What is left of the [proofs spec](../specs/proofs.md): MutantKit stops fake proofs and tests that cannot fail ([PROVER-PURPOSE]). User priority, 28 December 2026. It replaces the score tool of [Nimblesite/osprey](https://github.com/Nimblesite/osprey): the whole Lean judge lives here since 0.5.0, and whatever that tool refused is a test here (`tests/crusher/fakes.tsv`).

## The engine

- [x] `Undecided` in the model, the score and every reporter ([PROVER-UNDECIDED], [MODEL-STATUS])
- [x] `--prove` and `--refute` on the command runner: each mutant meets the proofs before the tests, a failed proof check is a kill only with a counterexample, and a deadline is `Undecided` ([PROVER-COMMAND], [PROVER-FIRST], [PROVER-OUTCOME], [PROVER-DEADLINE])
- [x] `--empty-check` on the command runner: a statement that says nothing stops the run before the first mutant ([PROVER-COMMAND], [PROVER-EMPTY])
- [ ] The run fails when the share of `Undecided` is too large to trust the score ([PROVER-REPORT])
- [x] Which test killed a mutant, and the run fails on a silent one ([PROVER-SILENT])
- [ ] Which proof killed a mutant, named by the proof command
- [ ] An empty check for tests in the `osprey-test` runner: every test run again with the code under test taken away ([PROVER-EMPTY])
- [ ] Two scores, tests and proofs, in every reporter; the note that a proof repeating the code is not detected ([PROVER-REPORT], [PROVER-MIRROR])

## Operators

- [ ] Operators that add: `core/unary.insert` (`x`→`-x`, `x`→`!x`), `core/arithmetic.insert` (`x`→`x + 1`, `x`→`x - 1`), `core/logical.insert` (a condition gains `&& false`, `|| true`) ([OPERATOR-KINDS])
- [ ] Operators that remove more than a unary operator or a call: a binary operand (`a + b`→`a`, →`b`), a statement, a branch, a guard ([OPERATOR-KINDS])
- [ ] Kills by kind (replace, remove, add) for each proof and test in every reporter; a check that kills none of one kind is named ([PROVER-KINDS])
- [ ] Read and add to the research: Delamaro, Offutt, Ammann, *Designing Deletion Mutation Operators* (ICST 2014) and Deng, Offutt, Li, *Empirical Evaluation of the Statement Deletion Mutation Operator* (ICST 2013). Not cited until read

## Lean, the first prover

- [ ] A Lean generator on Lean's own front end ([GENERATOR-PARSER]), with the operators of Mutate.lean that the research supports ([RESEARCH-PROOF-TOOLS], [OPERATOR-DEFAULT-SET])
- [x] The empty check for Lean: every theorem checked again with the definitions under test taken away. It refuses `True`, `x = x`, `f x = f x`, a statement about a copy, and each planted case of osprey's old `audit.test.sh` ([PROVER-EMPTY]): `scripts/check-fakes.sh`
- [ ] The refute step for Lean: an input that makes the statement false on the mutant, by decision procedure, then by sampling ([PROVER-OUTCOME])
- [x] Joint mutants: every function a theorem names made useless together ([PROVER-JOINT])
- [ ] A proved equivalence ignores the mutant ([PROVER-EQUIVALENT])
- [ ] `breaks` crashes with signal 11 on a claim that joins an equation of `Bool` and one of `Option` of an enumeration (`modifiers_exact` over Osprey's `modifier_rules.lean`): Lean's interpreter runs out of a broken heap while it computes the statement for a mix. The theorem is refused with `no answer`, so nothing false passes ([PROVER-JOINT])
- [ ] A conformance fixture: a Lean project with a known set of surviving mutants, silent proofs and refused statements ([CONFORM-SUITE])

## Osprey

- [ ] `osprey mutate` runs both checks on one list of mutants: `osprey test`, and the proofs over the code the compiler really emits ([MIGRATE-OSPREY], [PROVER-CHECKS])
- [ ] Osprey deletes its score tool: its CI runs the released check on every proof, and its scores and signatures read those verdicts

## Later

- [ ] Statement mutants ([PROVER-STATEMENT])
- [ ] Coq and Dafny verifiers, to hold the contract generic ([PROVER-CHECKS])

## Open

- How to refuse a proof that repeats the code ([PROVER-MIRROR]). Until something does, two reviewers who did not write the proof decide, as in osprey.
