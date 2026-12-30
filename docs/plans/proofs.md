# Proofs plan

What is left of the [proofs spec](../specs/proofs.md): MutantKit stops fake proofs and tests that cannot fail ([PROVER-PURPOSE]). User priority, 28 December 2026. It replaces the score tool of [Nimblesite/osprey](https://github.com/Nimblesite/osprey): the whole Lean judge lives here since 0.5.0, and whatever that tool refused is a test here (`tests/crusher/fakes.tsv`).

## Long-term goals

Critical, and never ticked off: they are what every release has to get closer to. Each release says how many of the planted copies it refuses.

- **A very simple function is never proven by its own code said again** ([PROVER-MIRROR-SIMPLE], [#46](https://github.com/Nimblesite/mutantkit/issues/46)). It shows as unproven until a claim from somewhere other than its code proves it.
- **No disguised copy of the code passes** ([PROVER-MIRROR-DISGUISED], [#47](https://github.com/Nimblesite/mutantkit/issues/47)). No tool can do this perfectly, so two reviewers who did not write a proof still read it.

## The fake check

- [ ] The fake check refuses each proof that it finds to only repeat the code, by name. 0.5.1 passes it and leaves a note in the `.answer` file ([PROVER-MIRROR])
- [ ] Plant disguised copies as tests, and count how many are refused ([PROVER-MIRROR-DISGUISED])
- [ ] The fake check is a command of its own: `--empty-check` leaves `mutantkit run` ([PROVER-MODES], [PROVER-EMPTY])
- [ ] The fake check takes the name of one proof or test. The Lean check judges a whole file today ([PROVER-MODES])

## The engine

- [ ] The run fails when the share of `Undecided` is too large to trust the score ([PROVER-REPORT])
- [ ] Which proof killed a mutant, named by the proof command
- [ ] An empty check for tests in the `osprey-test` runner: every test run again with the code under test taken away ([PROVER-EMPTY])
- [ ] Two scores, tests and proofs, in every reporter ([PROVER-REPORT])

## Operators

- [ ] Operators that add: `core/unary.insert` (`x`→`-x`, `x`→`!x`), `core/arithmetic.insert` (`x`→`x + 1`, `x`→`x - 1`), `core/logical.insert` (a condition gains `&& false`, `|| true`) ([OPERATOR-KINDS])
- [ ] Operators that remove more than a unary operator or a call: a binary operand (`a + b`→`a`, →`b`), a statement, a branch, a guard ([OPERATOR-KINDS])
- [ ] Kills by kind (replace, remove, add) for each proof and test in every reporter; a check that kills none of one kind is named ([PROVER-KINDS])
- [ ] Read and add to the research: Delamaro, Offutt, Ammann, *Designing Deletion Mutation Operators* (ICST 2014) and Deng, Offutt, Li, *Empirical Evaluation of the Statement Deletion Mutation Operator* (ICST 2013). Not cited until read

## Lean, the first prover

- [ ] A Lean generator on Lean's own front end ([GENERATOR-PARSER]), with the operators of Mutate.lean that the research supports ([RESEARCH-PROOF-TOOLS], [OPERATOR-DEFAULT-SET])
- [ ] The refute step for Lean: an input that makes the statement false on the mutant, by decision procedure, then by sampling ([PROVER-OUTCOME])
- [ ] A proved equivalence ignores the mutant ([PROVER-EQUIVALENT])
- [ ] `breaks` crashes with signal 11 on a claim that joins an equation of `Bool` and one of `Option` of an enumeration (`modifiers_exact` over Osprey's `modifier_rules.lean`): Lean's interpreter runs out of a broken heap while it computes the statement for a mix. The theorem is refused with `no answer`, so nothing false passes ([PROVER-JOINT])
- [ ] A conformance fixture: a Lean project with a known set of surviving mutants, silent proofs and refused statements ([CONFORM-SUITE])

## Osprey

- [ ] `osprey mutate` runs both checks on one list of mutants: `osprey test`, and the proofs over the code the compiler really emits ([MIGRATE-OSPREY], [PROVER-CHECKS])
- [ ] Osprey deletes its score tool: its CI runs the released check on every proof, and its scores and signatures read those verdicts

## Later

- [ ] Statement mutants ([PROVER-STATEMENT])
- [ ] Coq and Dafny verifiers, to hold the contract generic ([PROVER-CHECKS])
