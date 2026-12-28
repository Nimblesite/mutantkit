# MutantKit and the truth kernel

How MutantKit fits beside Osprey's proof kernel. Osprey's specs decide what a proof is and who accepts it: the [kernel](https://github.com/Nimblesite/osprey/blob/feat/overwatch-and-proof-kernel/docs/specs/language/0055-ProofKernelAndLeanBridge.md), [contracts](https://github.com/Nimblesite/osprey/blob/feat/overwatch-and-proof-kernel/docs/specs/language/0058-ContractsAndVerifiedCode.md) and [certified Datalog](https://github.com/Nimblesite/osprey/blob/feat/overwatch-and-proof-kernel/docs/specs/language/0059-CertifiedDatalogFacts.md). This page links to them and says only what MutantKit does about each. Read on 28 December 2026 at osprey `3b75ead2`. Where the two disagree, Osprey's specs win for Osprey's proofs, and the disagreement is listed in [KERNEL-CLASHES].

## The kernel accepts, MutantKit refuses [KERNEL-ROLE]

**Only the kernel accepts a proof.** MutantKit never does. It takes a proof the kernel has accepted and finds what that proof lets through. Passing MutantKit is not acceptance, and being accepted is not passing MutantKit: both are needed.

- Whatever MutantKit uses to propose an input or a proof (a tactic, a solver, a sampler, a model) is an untrusted producer. Only what a kernel has checked becomes a verdict.
- A verdict names the kernel, its version and the axioms the proof rests on. A proof that rests on an axiom outside the project's policy is refused.

## Lean first, then the replay [KERNEL-REPLAY]

The kernel spec asks for a theorem about compiled code to be checked in pinned Lean and then replayed in Osprey's kernel, with one mutation that still translates and fails at the theorem ([PROOF-ORACLE-COMPILER in the kernel spec](https://github.com/Nimblesite/osprey/blob/feat/overwatch-and-proof-kernel/docs/specs/language/0055-ProofKernelAndLeanBridge.md#translation-validation-of-compiler-output-proof-oracle-compiler)). For MutantKit that means:

- **A mutant that does not translate has not tested the proof.** It is `CompileError`, never a kill.
- **A verdict about an Osprey proof is final only when both agree.** What Lean alone has checked is marked "Lean only". When the two disagree the mutant is undecided, and the run fails ([PROVER-UNDECIDED]).
- **The kernel refusing for size is not a disproof.** It has fixed limits and may refuse a true proof. That is undecided too.
- **Never a kernel known to accept `False`.** Osprey's kernels released from 0.38.0 to 0.51.2 do ([#946](https://github.com/Nimblesite/osprey/issues/946)), so none of them may be the judge.

**Not built.** MutantKit's Lean check stops at Lean's kernel today. Every verdict it has given is "Lean only".

## Contracts, the Dafny-like part [KERNEL-CONTRACTS]

The contracts spec has its own gate: every precondition needs a real input that meets it, and every accepted example ships with single edits that must be rejected ([VERIFY-FALSIFY-VACUITY and VERIFY-MUTATION in the contracts spec](https://github.com/Nimblesite/osprey/blob/feat/overwatch-and-proof-kernel/docs/specs/language/0058-ContractsAndVerifiedCode.md)). MutantKit is built to run that gate, not to be a second one.

| The contracts spec asks for | MutantKit's part |
| --- | --- |
| Every precondition has an input that meets it | Look for the input. None found is undecided, and proven impossible is refused ([PROVER-ASSUMPTIONS]) |
| A weakened precondition, a strengthened result, a body off by one, a faulty handler, a removed termination measure | Kinds of mutation of the contract and of the code ([PROVER-STATEMENT], [OPERATOR-CATALOGUE]). A contract is edited through Osprey's own tree, never as text |
| A tampered proof term | A mutation of the evidence ([KERNEL-EVIDENCE]) |
| Nothing assumed in user code; assumptions about foreign functions are listed | The report lists every assumption a proof rests on ([PROVER-ASSUMPTIONS]) |

A law or contract is a claim like any other. If it stays true for useless code it is refused, however it was written.

**Built in Osprey today**, by its [plan](https://github.com/Nimblesite/osprey/blob/feat/overwatch-and-proof-kernel/docs/plans/proofs/contracts-and-verified-code.md): the export of the canonical tree, contracts on ranges with rejected examples of their own, and property testing with shrinking. General contracts, the vacuity check and the general mutation gate are specs only.

## Certified Datalog [KERNEL-DATALOG]

The Datalog spec requires every tampered certificate to be rejected, and every single-edit mutant of the engine and of the checker ([VERIFY-DATALOG-GATE-MUTATION in the Datalog spec](https://github.com/Nimblesite/osprey/blob/feat/overwatch-and-proof-kernel/docs/specs/language/0059-CertifiedDatalogFacts.md#12-gates-verify-datalog-gate)). MutantKit's part is to make both, run the checker and name each one that was accepted.

- The kinds of tampering are the ones that spec lists. MutantKit adds none of its own to the pass mark, and leaves none out.
- "No such fact" is a claim too, and is attacked the same way: remove a tuple from a finished stratum, or name an absent fact that is present.
- The proofs there are about the fact model. Whether the facts describe the compiled program is tested and not proved, so [PROVER-REAL] is not met by those proofs alone, and MutantKit says so.

**Nothing in that spec is built**, so there is nothing for MutantKit to run on yet.

## Tampered evidence [KERNEL-EVIDENCE]

Two different things get mutated, and they have opposite pass marks.

| What is changed | Passes when |
| --- | --- |
| The code or the claim | The proof is shown false, by an input ([PROVER-OUTCOME]). A proof that merely stops checking is undecided |
| The proof term or the certificate | The checker rejects it. No input is needed: the claim may still be true, and what is on trial is the checker |

The report keeps them apart and never adds them. An accepted tampered proof is not a survivor. It is a soundness defect in the checker, it stops the run, and it goes to the owner of the kernel. A change that leaves valid evidence, such as a second correct derivation, is not tampering and is not made.

**Not built.**

## What a gate reads [KERNEL-GATE]

Osprey's gates want every single-edit mutant rejected, with no exception. MutantKit reports facts and the gate applies its own rule, so each mutant gets its facts separately:

| Fact reported | Osprey's gate | MutantKit's run |
| --- | --- | --- |
| Shown false, by an input | Rejected | Killed |
| Stops checking, and no input was found | Rejected | Undecided: the run fails, unless a test kills the mutant ([PROVER-FIRST]) |
| Still checks | Not rejected | Goes on to the tests |
| Proven equal to the original ([PROVER-EQUIVALENT]) | **Not rejected** | Its own result, never counted as rejected or killed |

A gate that meets a mutant proven equal therefore fails. The way out is a different edit, not an exception.

**Not built.** The Lean check does not yet print these as separate facts for a gate to read.

## Where the two disagree [KERNEL-CLASHES]

Open, for the owners of both. Nothing here is settled by this page. What a gate counts as rejected is settled, in [KERNEL-GATE].

| Osprey's specs | MutantKit today | Proposed |
| --- | --- | --- |
| Lean, then the replay in Osprey's kernel | Lean's kernel alone | Mark verdicts "Lean only" until the replay exists ([KERNEL-REPLAY]) |
| Compare the exact axioms of each theorem | The Lean check does not look at axioms | List them, and refuse those outside the policy |
| Budgets count steps, never time, so the same source gives the same answer | Deadlines are in time ([PROVER-DEADLINE], [RUNNER-TIMEOUT]) | Steps decide a proof's verdict. Time only stops a hung process, and that is undecided |
| Lean is pinned to 4.25.0 | Proofs for other Lean versions can be judged | Those verdicts stay "Lean only": the replay is for the pinned version |
