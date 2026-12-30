# Crusher checklist

**Find bullshit proofs and tests.** The goal is zero bullshit proofs in the proof score and zero bullshit tests in coverage. Mutation testing is the evidence. Zero surviving mutants is the benchmark, not the goal.

⛔ **MutantKit still fails at its task**: [what gets through](../specs/proofs.md#-mutantkit-still-fails-at-its-task-prover-status). A CAUGHT below is one example caught, not a kind of fake shut out.

Worked top to bottom. A box is ticked only with the commit and the output of the run named in it. Until then the row is **NOT CAUGHT** or **NOT DONE**: no "partly", no "should". Nothing in the tool may name a proof, a file or an example to get a catch. What is left of the spec beyond this list is in [proofs.md](proofs.md).

A catch needs all of: the real withdrawn proof or bullshit test, the command, MutantKit's own output, the commit, a CI test in this repository that repeats it, and a good proof or test passing the same command.

## 1. Orders (Christian, 28 December 2026)

- [x] **Undecided fails the whole run.** Any undecided mutant, deadlines included: exit 2, each one named with its reason, no option turns it into a pass. Run: engine tests `proofs: each mutant meets the proofs first…` and `proofs: verdicts hold side by side…` (`prover_e2e.ospml`, `undecidedFailsTheRun`), which also rerun `mutantkit report --threshold 0 --max-compile-error 100` on the stored run and get exit 2.
- [ ] **Comprehensive mutations on by default.** Change, add and remove operators, swap values, swap inputs and arguments, change constants and conditions, drop or reorder statements, return a constant, break several functions together. A run that leaves a kind out cannot report zero survivors. Run: a generator test that lists a fixture with no `--operators` and gets every kind; an engine test where a run with a kind switched off refuses to say "No survivors".
- [ ] **Mutants made per kind in every report.** Run: report test with the count for each kind.
- [ ] **The catalogue**, each kind `built` or `not built`, in the spec with its research.
- [ ] **Three verdicts for each proof and test by name**: (1) it says something; (2) it notices changes: exactly which mutants fail it and which pass; (3) it is about the code the compiler really produces. Run: an engine test on a fixture with one check failing each verdict, and the real run in section 5.
- [ ] **Likely values first.** On each mutant, look for one input that makes the claim false from 0, 1, -1, largest, smallest and either side of each limit in the code; Lean confirms it. Survivors go to the slower search. Time per mutant in the report. Run: the section 5 run with times before and after.
- [ ] **Every mutant ends caught by a proof, caught by a test, or proven equal** to the original for every input by a proof or exhaustive check MutantKit reruns. Never a hand-kept skip list. Run: section 5 at zero survivors.
- [ ] **"We can depend on it"** written in the spec as checks that pass or fail.
- [ ] **Limits written down**: MutantKit cannot show a claim is the right one, nor fully settle whether it repeats the code. That stays with the signers.
- [ ] **Lean mutation.** Built in `src/lean/Crush.lean`, on Lean's own elaborated terms: every definition a theorem names made useless together, then single small edits (change, add, remove, constants) of each definition against every theorem that names it; survivors and undecided fail the run. Useless code is in CI; small edits are not yet (100 s on the deadline file) and recursive definitions are not edited. Still open: mutate the Lean definitions the proofs are about, with the same full set of changes, and recheck the theorems. A theorem that still passes on broken definitions is named with the mutants it missed. Run: section 3. **One judge:** osprey's (`Audit.lean`, `Breaks.lean`, `Compiles.lean`, `Holes.lean`, `Sampling.lean`, `Stated.lean`, `Useless.lean`) moved to `src/lean` in 0.5.0 and is kept nowhere else. `src/lean/Crush.lean` lists the theorems (private ones too) and takes a second look only at what it cannot decide.
- [ ] **The slogan** in the README (done) and the proofs spec, in his words.
- [ ] **One-way ratchet in CI.** Once a kind of fake is caught, CI fails if it stops being caught. Once a mutant is killed, CI fails if it survives again. Nothing is loosened to go green. Run: a CI step that replays every CAUGHT row of this file and compares each run's killed mutants with a committed list that only grows; a test that plants a regression in each and sees the step fail.

## 2. The mutator for Osprey source

- [x] The saved mutator work is committed and its six tests pass. Run: `osprey test src/osprey/packages/generator-osprey/tests` → `tests=6 passed=6`. The two failures were one stale number: operators described, 6 before, 16 now.
- [ ] **No test asserts a single mutant of the new kinds.** `core/literal.integer`, `core/parameter.swap`, `core/argument.swap`, `core/call.unwrap`, `core/unary.insert`, `core/arithmetic.remove`, `core/relational.remove`, `core/logical.remove`: each gets a fixture with the full expected list written by hand from the source, in both flavors, and every mutant parsed by the compiler.
- [ ] 70 of 235 mutants of the first real run did not compile (26 `parameter.swap`, 28 `call.unwrap`). Use the types: a parameter is replaced only by one of the same type. Blocked on what `osprey --ast-json` gives; if it gives no types, an issue on osprey and a row in [osprey-gaps.md](osprey-gaps.md).
- [ ] Drop or reorder a statement, return a constant, force a condition.
- [ ] Joint mutants: every function a statement names made useless together ([PROVER-JOINT]).

## 3. The fifteen withdrawn proofs

All in Nimblesite/osprey under `src/toolchain/benchmarks/proof/tools/`, read at `99742d3a`, the last commit where they counted; `43b00df5` withdrew them because each stays true when the code it names is replaced by useless code. They are Lean theorems about Lean definitions, so every one needs the Lean mutator of section 1. Mutate.lean passed eight of them and lean-audit flagged none. **15 of 15 CAUGHT.** Command: `scripts/check-crusher.sh` (in `make _proofs`, so CI repeats it), which runs `scripts/crush.sh <proof module> <code module>` on the files at that commit, each checked against a pinned SHA-256. It exits 1 on each file with a refused theorem and names it; the same command passes `enter_finally_shields` and `kind_is_the_remainder`, which Osprey's review calls sound, and refuses a planted `x = x` while passing the sound theorem beside it. Expected verdicts and where each comes from: [verdicts.tsv](../../tests/crusher/verdicts.tsv). Not yet through `mutantkit run`: the check is run directly.

| # | Theorem | Proof file | Code file | Status |
| --- | --- | --- | --- | --- |
| 1 | `runtime.ArcCountProofs.fits_header` | ArcCountProofs.lean | arc_count.lean | **CAUGHT**: STAYS TRUE FOR USELESS CODE |
| 2 | `runtime.ArcCountProofs.frees_iff_drop_empties` | ArcCountProofs.lean | arc_count.lean | **CAUGHT**: STAYS TRUE FOR USELESS CODE |
| 3 | `runtime.DeadlineRulesProofs.asks_clock_iff_clock_matters` | DeadlineRulesProofs.lean | deadline_rules.lean | **CAUGHT**: STAYS TRUE FOR USELESS CODE |
| 4 | `runtime.DeadlineRulesProofs.shields_roundtrip` | DeadlineRulesProofs.lean | deadline_rules.lean | **CAUGHT**: STAYS TRUE FOR USELESS CODE |
| 5 | `runtime.DeadlineRulesProofs.skipping_the_clock_changes_nothing` | DeadlineRulesProofs.lean | deadline_rules.lean | **CAUGHT**: STAYS TRUE FOR USELESS CODE |
| 6 | `runtime.GpuFaultRulesProofs.chunk_stays_inside` | GpuFaultRulesProofs.lean | gpu_fault_rules.lean | **CAUGHT**: stays true with `chunkLanes` right on every way through but one, which makes 1 lane of 100 |
| 7 | `runtime.GpuFaultRulesProofs.first_failing_lane_wins` | GpuFaultRulesProofs.lean | gpu_fault_rules.lean | **CAUGHT**: stays true with `faultWord` always 0 and `chunkMax` 0, found by `scripts/crush.sh` |
| 8 | `types.PositivityProofs.call_knots_iff` | PositivityProofs.lean | positivity.lean | **CAUGHT**: refused, because the claim is worded with a type made of the code that it is about, so it can't be tried on other code |
| 9 | `types.PositivityProofs.knots_iff_hands_itself` | PositivityProofs.lean | positivity.lean | **CAUGHT**: refused, because the claim is worded with a type made of the code that it is about, so it can't be tried on other code |
| 10 | `types.PositivityProofs.places_are_the_handed_ones` | PositivityProofs.lean | positivity.lean | **CAUGHT**: refused, because the claim is worded with a type made of the code that it is about, so it can't be tried on other code |
| 11 | `types.PositivityProofs.reach_is_what_names_lead_to` | PositivityProofs.lean | positivity.lean | **CAUGHT**: refused, because the claim is worded with a type made of the code that it is about, so it can't be tried on other code |
| 12 | `types.PositivityProofs.taken_are_the_handed_ones` | PositivityProofs.lean | positivity.lean | **CAUGHT**: refused, because the claim is worded with a type made of the code that it is about, so it can't be tried on other code |
| 13 | `types.TypeRulesProofs.mapped_mentions_iff` | TypeRulesProofs.lean | type_rules.lean | **CAUGHT**: STAYS TRUE FOR USELESS CODE |
| 14 | `types.TypeRulesProofs.no_such_variable_iff_unchanged` | TypeRulesProofs.lean | type_rules.lean | **CAUGHT**: STAYS TRUE FOR USELESS CODE |
| 15 | `types.TypeRulesProofs.replacements_compose` | TypeRulesProofs.lean | type_rules.lean | **CAUGHT**: STAYS TRUE FOR USELESS CODE |

- [ ] **Then the 11 signed proofs that make up Osprey's score**, then every other proof in Osprey: each one that lets a break through is listed by name with the mutants. Read-only on Osprey: report, never change it. Run: one `mutantkit run` per proof file, outputs kept under `/mnt/project-files/mutantkit/runs/`.

- [ ] **Verdict: Bullshit Proof** / **Verdict: Bullshit Test** in the HTML report, big, slow pulse, still glow under reduced motion, evidence under it. Only for a check a run shows worthless: always true, or about a handcrafted model. A weak one names what it missed; one never reached says it was not tested. Test both ways.
- [ ] **About the real code** [PROVER-REAL]: the tool regenerates the shipped code from the definitions, or retranslates the emitted IR, and compares. No link shown, or a Lean formula the real code does not reference: Bullshit Proof. A helper a linked proof depends on, by Lean's own dependencies, is part of that proof. The report says which link each proof has; an IR proof is never called correct by construction. `proofs/MutantKit.lean` is the first real example and is not exempt.
- [ ] **Explanatory mark**: only an explicit mark by the user on one proof turns the verdict into "Explanatory: counts for nothing". The tool never adds or guesses it, agents never add it, and the report lists every mark and the new ones.
- [ ] **Zedlang**: the same command on a Lean project that is not Osprey; results kept out of this repository.

## 4. Kinds of bullshit

| Kind | Real example | Status |
| --- | --- | --- |
| Says nothing (`x = x`) | planted at test time only, with the warning | **CAUGHT**: `scripts/check-crusher.sh` refuses `planted x = planted x` and passes `planted x = x + 1` |
| Survives junk code, one function | replacements_compose | **CAUGHT** |
| Survives junk code, two functions together | shields_roundtrip | **CAUGHT** |
| Holds only for picked or small inputs | allAbove_cases, anyAbove_cases (`>` → `>=` survives) | NOT CAUGHT on a real proof yet. Planted ones are caught: `ChosenProofs` in `fakes.tsv`, "it only runs inputs that somebody chose" |
| Assumes what the code never checks | fieldEnd_exact | NOT CAUGHT on a real proof yet. Planted ones are caught: a hypothesis whose comment names no check in the code is refused by name ([PROVER-GIVEN](../specs/proofs.md)) |
| Just repeats the code | none picked yet | NOT CAUGHT. First try: a proof killed by every mutant of its function and by no mutant elsewhere, whose statement unfolds to the definition, is listed for the signers; whether it can be refused is open ([PROVER-MIRROR]) |
| Proofs the tools could not decide | the eight Mutate.lean passed | **CAUGHT**, all 8 |
| chunk_stays_inside | itself | **CAUGHT** |
| Unit tests that cannot fail | to be taken from Osprey's history | NOT CAUGHT |

### The corpus of planted fakes

⚠️ **Test data.** The theorems of `tests/crusher/planted` were written to be worthless, beside sound ones that must pass. They turn no row above to CAUGHT: that takes a real proof.

[`corpus.tsv`](../../tests/crusher/corpus.tsv) lists each fake the kit stamps, its smell and what the kit said. `scripts/check-planted.sh` judges all 236 theorems again and fails when one stamp is missing or one is too many. CI runs it as `make _proofs PART=PlantedA` to `PlantedE`.

| Smell | Stamped `Verdict: Bullshit Proof` |
| --- | --- |
| Says nothing | 42 of 42 |
| Picked inputs | 21 of 21 |
| Assumes too much | 37 of 37 |
| About a hand-made copy | 10 of 10, when the real code is a module of its own |
| Rests on `sorry` or an axiom of its own | 17 of 17 |
| Just repeats the code | 0 of 10. **NOT CAUGHT** ([PROVER-MIRROR]) |
| Misses a break, and is needed | 37, never stamped: 24 lean on a neighbour, 9 are weak and 4 undecided, and each of those fails the run |
| Sound | 62, none stamped |

## 5. The first real piece: Osprey's `short_circuit.osp`

First run, 28 December 2026, mutator before commit: 235 mutants, 106 killed, 55 survived, 4 undecided, 70 did not compile, 6.3 s each, exit 0.

- [ ] The run is repeatable from this repository against a read-only osprey checkout, and CI runs it.
- [ ] It exits non-zero while anything below is open, and names it.
- [ ] `>` → `>=` in `allAbove` and `anyAbove`: reported against `allAbove_cases` and `anyAbove_cases` by name as "picked inputs only".
- [ ] The seven record-equality theorems no mutant showed false: mutants reach the generated equality code, or the report says the code they are about was never mutated.
- [ ] The refute step no longer fails when a mutant removes a name the statement uses.
- [ ] The 4 undecided are decided.
- [ ] The 55 survivors: each caught, or proven equal by a check MutantKit reruns.
- [ ] The 70 that did not compile: under the limit by typed mutation, not by raising the limit.
- [ ] Zero survivors on this file, then the next gate (operators, bounds-phi, safety, try-finally).

## 6. This repository

- [ ] CI green on PR 32: duplication under the 3.00% ceiling by removing duplicated code and tests, no assertion dropped.
- [ ] `proofs/MutantKit.lean` says of itself that nothing ties it to the compiled code. By the rule "a proof covers shipped code or it is deleted" it counts for nothing: tie it or delete it.
- [ ] MutantKit run on itself with zero survivors.
