# Crusher checklist

**Find bullshit proofs and tests.** The goal is zero bullshit proofs in the proof score and zero bullshit tests in coverage. Mutation testing is the evidence. Zero surviving mutants is the benchmark, not the goal.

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
- [ ] **Lean mutation.** Mutate the Lean definitions the proofs are about, with the same full set of changes, and recheck the theorems. A theorem that still passes on broken definitions is named with the mutants it missed. Run: section 3.
- [ ] **The slogan** in the README (done) and the proofs spec, in his words.
- [ ] **One-way ratchet in CI.** Once a kind of fake is caught, CI fails if it stops being caught. Once a mutant is killed, CI fails if it survives again. Nothing is loosened to go green. Run: a CI step that replays every CAUGHT row of this file and compares each run's killed mutants with a committed list that only grows; a test that plants a regression in each and sees the step fail.

## 2. The mutator for Osprey source

- [x] The saved mutator work is committed and its six tests pass. Run: `osprey test src/osprey/packages/generator-osprey/tests` → `tests=6 passed=6`. The two failures were one stale number: operators described, 6 before, 16 now.
- [ ] **No test asserts a single mutant of the new kinds.** `core/literal.integer`, `core/parameter.swap`, `core/argument.swap`, `core/call.unwrap`, `core/unary.insert`, `core/arithmetic.remove`, `core/relational.remove`, `core/logical.remove`: each gets a fixture with the full expected list written by hand from the source, in both flavors, and every mutant parsed by the compiler.
- [ ] 70 of 235 mutants of the first real run did not compile (26 `parameter.swap`, 28 `call.unwrap`). Use the types: a parameter is replaced only by one of the same type. Blocked on what `osprey --ast-json` gives; if it gives no types, an issue on osprey and a row in [osprey-gaps.md](osprey-gaps.md).
- [ ] Drop or reorder a statement, return a constant, force a condition.
- [ ] Joint mutants: every function a statement names made useless together ([PROVER-JOINT]).

## 3. The fifteen withdrawn proofs

All in Nimblesite/osprey under `src/toolchain/benchmarks/proof/tools/`, read at `99742d3a`, the last commit where they counted; `43b00df5` withdrew them because each stays true when the code it names is replaced by useless code. They are Lean theorems about Lean definitions, so every one needs the Lean mutator of section 1. Mutate.lean passed eight of them and lean-audit flagged none. A row is CAUGHT when `mutantkit run` on that file at `99742d3a` exits non-zero naming the theorem and the mutants it let through, and the same command passes a signed proof of osprey's `signatures.txt`.

| # | Theorem | Proof file | Code file | Status |
| --- | --- | --- | --- | --- |
| 1 | `runtime.ArcCountProofs.fits_header` | ArcCountProofs.lean | arc_count.lean | NOT CAUGHT |
| 2 | `runtime.ArcCountProofs.frees_iff_drop_empties` | ArcCountProofs.lean | arc_count.lean | NOT CAUGHT |
| 3 | `runtime.DeadlineRulesProofs.asks_clock_iff_clock_matters` | DeadlineRulesProofs.lean | deadline_rules.lean | NOT CAUGHT |
| 4 | `runtime.DeadlineRulesProofs.shields_roundtrip` | DeadlineRulesProofs.lean | deadline_rules.lean | NOT CAUGHT |
| 5 | `runtime.DeadlineRulesProofs.skipping_the_clock_changes_nothing` | DeadlineRulesProofs.lean | deadline_rules.lean | NOT CAUGHT |
| 6 | `runtime.GpuFaultRulesProofs.chunk_stays_inside` | GpuFaultRulesProofs.lean | gpu_fault_rules.lean | NOT CAUGHT |
| 7 | `runtime.GpuFaultRulesProofs.first_failing_lane_wins` | GpuFaultRulesProofs.lean | gpu_fault_rules.lean | NOT CAUGHT |
| 8 | `types.PositivityProofs.call_knots_iff` | PositivityProofs.lean | positivity.lean | NOT CAUGHT |
| 9 | `types.PositivityProofs.knots_iff_hands_itself` | PositivityProofs.lean | positivity.lean | NOT CAUGHT |
| 10 | `types.PositivityProofs.places_are_the_handed_ones` | PositivityProofs.lean | positivity.lean | NOT CAUGHT |
| 11 | `types.PositivityProofs.reach_is_what_names_lead_to` | PositivityProofs.lean | positivity.lean | NOT CAUGHT |
| 12 | `types.PositivityProofs.taken_are_the_handed_ones` | PositivityProofs.lean | positivity.lean | NOT CAUGHT |
| 13 | `types.TypeRulesProofs.mapped_mentions_iff` | TypeRulesProofs.lean | type_rules.lean | NOT CAUGHT |
| 14 | `types.TypeRulesProofs.no_such_variable_iff_unchanged` | TypeRulesProofs.lean | type_rules.lean | NOT CAUGHT |
| 15 | `types.TypeRulesProofs.replacements_compose` | TypeRulesProofs.lean | type_rules.lean | NOT CAUGHT |

- [ ] **Then the 11 signed proofs that make up Osprey's score**, then every other proof in Osprey: each one that lets a break through is listed by name with the mutants. Read-only on Osprey: report, never change it. Run: one `mutantkit run` per proof file, outputs kept under `/mnt/project-files/mutantkit/runs/`.

## 4. Kinds of bullshit

| Kind | Real example | Status |
| --- | --- | --- |
| Says nothing (`x = x`) | planted at test time only, with the warning | NOT CAUGHT on a real Lean file. Caught only for a made-up empty check in the engine's own tests, which shows the wiring and nothing else |
| Survives junk code, one function | PositivityProofs | NOT CAUGHT |
| Survives junk code, two functions together | shields_roundtrip | NOT CAUGHT |
| Holds only for picked or small inputs | allAbove_cases, anyAbove_cases (`>` → `>=` survives) | NOT CAUGHT: the first real run showed the survivor, and exited 0 |
| Assumes what the code never checks | fieldEnd_exact | NOT CAUGHT. First try: drop each hypothesis the code does not establish and see whether the theorem is then false on the unmutated code |
| Just repeats the code | none picked yet | NOT CAUGHT. First try: a proof killed by every mutant of its function and by no mutant elsewhere, whose statement unfolds to the definition, is listed for the signers; whether it can be refused is open ([PROVER-MIRROR]) |
| Proofs the tools could not decide | the eight Mutate.lean passed | NOT CAUGHT |
| chunk_stays_inside | itself | NOT CAUGHT |
| Unit tests that cannot fail | to be taken from Osprey's history | NOT CAUGHT |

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
