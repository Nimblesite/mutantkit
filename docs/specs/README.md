# Specs

| Spec | What it fixes |
| --- | --- |
| [Framework](framework.md) | The four roles, the model, generators, runners, execution, scheduling, scoring, reports, the plugin protocol, conformance, how dart_mutant and Osprey move onto it, and what it needs from Osprey and its pin |
| [Research](research.md) | The 79 papers and 13 tools the framework's decisions rest on, each with the decision it drives |
| [Proofs and tests that cannot fail](proofs.md) | Why MutantKit exists ([PROVER-PURPOSE]). Proofs as checks beside tests: a check that cannot fail stops the run, a mutant is killed only by a counterexample, and a proof that no longer checks is undecided ([PROVER-CHECKS]) |
| [Catalogue of mutations](operators.md) | Every kind of change, its research, and which generator makes it today ([OPERATOR-CATALOGUE]) |
| [MutantKit and the truth kernel](truth-kernel.md) | What MutantKit may and may not say beside Osprey's proof kernel, contracts and Datalog specs ([KERNEL-ROLE]) |
| [Model](../models/mutation.td) | Every type that crosses a role boundary, in typeDiagram |
| [C generator](generator-c.md) | Rank 1 in-process C generator over `libclang`, type-aware operators, arid/equivalence filters, and C conformance corpus ([GENERATOR-C]) |
| [AnTT generator](generator-antt.md) | Breaks AnTT code through AnTT's own typed tokens, so a proof is judged like a test ([GENERATOR-ANTT]) |
