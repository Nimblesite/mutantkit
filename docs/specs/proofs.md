# Proofs and tests that cannot fail

Why MutantKit exists, and how it puts proofs to the same question it puts to tests. The reasons are in [the research](research.md#proofs-as-checks-research-proofs), cited by key.

## ⛔ MutantKit still fails at its task [PROVER-STATUS]

**Its one job is that no fake proof and no bad signature counts. It doesn't do that job yet.** On 29 December 2026 an auditor attacked Osprey's CI, which runs MutantKit on every proof, in 11 ways (Osprey `408ec5f5`, MutantKit `6ef3b08`). **6 came out green.** Don't rely on a green verdict while a line stands here.

| Attack that came out green | Where the hole is |
| --- | --- |
| An `x = x` fake was never judged, because its line in the list of proofs had two spaces around the bars | Osprey's CI job |
| One outsider's commit brought both signatures, because its message named both sessions | Osprey's CI job |
| A commit on a proof that names no session was not noticed | Osprey's CI job |
| The second signer's two breaks were the first one's with a space and a pair of brackets | Osprey's CI job |
| Inputs of only 0 and 1 passed as ordinary ones, written `true` and `false` | Osprey's CI job |
| The other signer's words passed as the second signer's own, with one word added | Osprey's CI job |

All six are in the scripts around MutantKit (`scripts/proof/` in Osprey), which choose what MutantKit gets to see and check the signatures. A judge that is not shown a fake catches nothing, so they count against it all the same.

A second auditor went at `c13587b` on 29 December 2026: the holes `EdgeU`, `Spike` and `WordB` in MutantKit itself, and eight new limits that are off by one. None got through, so those lines are gone.

A third auditor went at `5f9720d` on 29 December 2026, which ran library files as native code and kept checked ones in a folder. Two attacks got through: a library whose function had the symbol of MutantKit's own broken copy (`NativeProofs` in the corpus), and a file planted in that folder. Both ways of saving time are out again.

The same auditor went at `50997aa`. Four proofs with chosen inputs got through behind a full claim about something else (`PickA`, `PickB`, `PickC` and `GapC` in the corpus), and the same trick worked on compiled code (`EmittedPick`). All five are planted and refused now ([PROVER-HOLES]). The auditor tried `PickA` and `GapC` again on `20292bd`, and failed.

`20292bd` let through three more: a range beside chosen inputs (`RangeA`, `RangeB`), and a function type under another name (`RuleA`). In compiled code a range did the same (`EmittedRange`). `554c517`, which caught those, let through claims that skip one input in many: 600 (`SOneN`), every 64th number (`SModN`), 502 to 999 (`SBand`), and a rule for two numbers that is checked only where they are equal (`PairB`). It also refused honest lemmas that name no code. All of them came from trying inputs, so passing no longer depends on that ([PROVER-CHOICE]). All are planted and refused now. This line stays until the auditor has tried again.

The auditor tried again what `944d164` and `3946e22` let through about compiled code: runs that never reach the code (`no_steps`, `one_too_many`) and a memory that the author picked (`next_five`). None got through `5331b61`.

Two others did. A claim ran a function without its name where it ran: by the bare number 1 (`bare_number`), or with that number as how many steps another one may take (`as_steps`). Every function that a claim runs is worked out now. The auditor tried both again on `d211521`, and a module of the author's own, and failed.

`d211521` let through a file that only had the right name. `LlvmSubset/Extra.lean` got the module, threw it away and answered from the number (`thrown_away`), and `LlvmSubset/Orders.lean` held the chosen inputs (`in_the_folder`). Now a definition is the machine for what it does ([PROVER-CHOICE]). The auditor tried again on `66ffc8c`, and failed.

`66ffc8c` let through the oldest fake there is, a handwritten copy (`typed_copy`): a definition in that folder threw the module away and ran a body that its author had typed, which was equal to the shipped one that day. Now it has to run the body of whatever module it gets. The auditor tried that and three runners that spare one input again on `ff30597`, and failed.

Not solved:

- **A disguised copy of the code** ([PROVER-MIRROR-DISGUISED]). A proof that only repeats the code is refused: 0 of the 10 planted ones in 0.5.1, all 10 since. One that hides it behind enough extra maths still passes. Whoever signs a proof has to see it and refuse it.
- **A reader in a library that looks away from some input.** Whoever signs a claim about a text answers for its reader ([PROVER-CHOICE]).

A line goes only when the auditor has tried that attack again and failed.

## Why MutantKit exists [PROVER-PURPOSE]

**MutantKit exists to stop fake proofs and tests that cannot fail.** Both are checks that pass while they enforce nothing.

> **MutantKit isn't just normal mutation testing. It's an industrial strength bullshit-verification CRUSHING MACHINE!!!**

What it has been shown to catch so far, and nothing else, is in the [checklist](../plans/crusher-checklist.md). This page is the rules it has to meet.

**The goal: no fake proof counts in a proof score, and no fake test counts as coverage.** Mutation testing is the evidence for that. Zero surviving mutants is the benchmark, not the goal ([SCORE-ZERO]).

The same evidence serves a second purpose: it shows that the code cannot behave in any other way without a check noticing. It shows this for the kinds of change MutantKit makes, and it pins what the code does today, right or wrong.

### What is in scope [PROVER-SCOPE]

The goal is what has been judged possible, in this order. The [checklist](../plans/crusher-checklist.md) says what a run has shown.

| When | What |
| --- | --- |
| Now | Refuse by name each known fake proof still not caught, then the first fake unit test |
| Next | The check that a proof is about the real code ([PROVER-REAL]), the plain verdict in the report, and a CI ratchet so that what is caught stays caught |
| Later | Zero survivors on the whole of a large project, a designed report, and provers other than Lean |
| Long-term goals | No function counts as proven by its own code said again ([PROVER-MIRROR-SIMPLE]), and no disguised copy passes ([PROVER-MIRROR-DISGUISED]) |
| Never claimed | That a claim is the right one, or that every copy of the code is recognised ([PROVER-MIRROR]) |

Some statements no tool can decide, so no promise is made that every proof gets an answer. A proof without one fails the run until somebody rewrites it ([PROVER-UNDECIDED]).

- A proof checker says a proof establishes its statement. It does not say the statement constrains the code ([Ammanamanchi2026]). So a proof is accepted, signed and counted while it says `x = x`, speaks of a copy of the code, or is true of any function.
- A test runner says a test passed. It does not say the test could have failed. So a test is green, and counted in coverage, while it asserts `true`, swallows the error, or compares the code with itself ([Ball2008]).

Reading them does not catch these, and neither does the tool that runs them: 22.7% of specifications a verifier accepted had no postcondition at all ([Misu2026]), and five widely used Lean benchmarks held 398 certified defects ([Ammanamanchi2026]). One question does: **break the code, and does the check fail?** A check that survives every break is a weakness in what was verified ([Groce2018b]), and for model checking it is the definition of what a specification does not cover ([Chockler2001], [Chockler2003]). MutantKit asks that question mechanically, of every proof and every test, on every run, and fails the run on the answer. No person, no agent and no model gets to say a check is real: a mechanical check catches what a judging model accepts ([Mei2026]).

Three rules follow, for proofs and tests alike, and everything below serves them.

1. **A check that cannot fail is a fake** ([PROVER-EMPTY]; vacuity, [Kupferman2008], [Ball2008], [Che2026]). The fake check says so of `x = x` and `expect(true)` by name.
2. **Only a real failure kills** ([PROVER-OUTCOME]). For a proof that is an input that makes its statement false ([Fellner2019]); a proof script that merely stops working shows nothing ([Celik2019], [Misu2026]). For a test it is a failed assertion; a build that broke or a runner that died shows nothing ([SCORE-HONEST]).
3. **A check that catches nothing fails the run** ([PROVER-SILENT]; coverage, [Chockler2001], [Li2026]), by name.

And the proofs go first ([PROVER-FIRST]): a mutant a proof catches never reaches the tests, and a proof that fails on the untouched code stops the whole run.

Catching weak tests is why mutation testing exists ([DeMillo1978]). Holding proofs to the same question, and failing the run by name, is why this framework does.

## Two modes, never together [PROVER-MODES]

MutantKit answers two different questions, each in a run of its own. No command does both.

| Mode | It looks at | It asks | It answers |
| --- | --- | --- | --- |
| **Mutation testing** | The code of a project, with all its checks | How many small changes to the code does something notice? | A mutation score and the survivors |
| **The fake check** | One test or one proof | Can this fail for a good reason, or is it a fake? | Real, fake or undecided, by name and with the reason |

- **One cannot stand in for the other.** A proof that only says the code again fails on every mutant, so it gets a full score. The fake check refuses it ([PROVER-MIRROR]).
- **The fake check gives no score, and a mutation run gives no verdict on whether a check is a fake.**
- **One test or proof is what gets judged.** Its helper steps and the other proofs of its file are read where the verdict depends on them ([PROVER-FAMILY]), and get no verdict from that. Judging a file or a folder is the same question asked for each check in it.

The fake check is `mutantkit fake-check` ([PROVER-FAKE-CHECK]). For Lean it asks the check of [PROVER-BINARY], which reads the whole file, and answers for the one proof.

## Three verdicts for every check [PROVER-VERDICTS]

Every test and every proof gets a verdict by name on each of three questions. A check that fails one does not count.

| Question | Passes when | Rule |
| --- | --- | --- |
| Does it say something? | It fails when the code under test is taken away | [PROVER-EMPTY] |
| Does it notice changes? | It kills mutants that reach its code; the report lists the ones it caught and the ones it let through | [PROVER-SILENT], [PROVER-REPORT] |
| Is it about the real code? | It was run against what the build really produced from each mutant, not against a copy | [PROVER-REAL] |

### About the real code [PROVER-REAL]

A mutant is made in the source people edit and goes through the real build. A proof is then checked against what came out of that build.

**A proof about a hand-made model is a fake proof, the same as `x = x`.** It does not prove the code people run. The run is refused and the proof is named, however strong its statement is and however many changes to the model it notices. The reasons are named too: no build step makes the shipped code from the definitions, and no build step makes the definitions from the shipped code. A comment that names the source file is not such a step.

[Hariri2019] is why the edit is made in the source and not in the compiler's output.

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
  tests -- yes, and the proofs were undecided --> undecided[Undecided: the run fails]
```

## Proofs come first [PROVER-FIRST]

Each mutant meets the proofs before the tests. A mutant a proof kills is caught there and never reaches the tests: the proof is the stronger check, it speaks for every input, and running tests on a mutant already shown wrong buys nothing. Checking is the cost that limits mutation of proofs ([Jain2020]), and stopping at the first check that kills is how mutation testing is made affordable ([Zhang2013]). A mutant the proofs pass, or cannot decide, goes on to the tests.

| The proofs on the mutant | Then the tests | Status |
| --- | --- | --- |
| A statement is shown false | Do not run | `Killed`, by the proofs |
| Still check | Fail | `Killed`, by the tests |
| Still check | Pass | `Survived` |
| Undecided | Fail | `Killed`, by the tests |
| Undecided | Pass | `Undecided`, and the run fails ([PROVER-UNDECIDED]) |

The same order holds on the unmutated project. A proof that fails there stops the whole run: no mutant is judged, by a proof or by a test, and no score is printed ([EXEC-PIPELINE]).

## A check that cannot fail [PROVER-EMPTY]

The fake check ([PROVER-MODES]) runs one test on the code, takes the code away and runs it again. One that still passes is true of any code, so no change to the code can ever make it fail: `expect(true)`, a swallowed error, an expected value computed by the code under test. It is a fake, named with the reason.

- **A copy each time.** The test runs on one copy of the project as it is, and on a second one after a command of the user has taken the code away. The project itself is never written.
- **Both copies have to build.** A test that fails only because nothing compiles has noticed nothing, so that is undecided.
- **Undecided, never real:** the test fails on the code as it is, the command ran no test or none of that name, nothing was taken away, or a command ran out of time or did not start.
- **A test tool that names its tests** ([RUNNER-CAPS]) is asked about that one test, whatever the others do.
- **A proof is not asked this way.** Its script can stop working for reasons that say nothing about its statement ([PROVER-OUTCOME]), so the judge of its prover decides: `True`, `x = x`, `f x = f x`, a statement about a copy.

It is the vacuity check of model checking, carried to proofs and tests: a specification satisfied in a way that depends on nothing it was meant to constrain ([Chockler2003], [Kupferman2008]), a suite that still passes a harder specification ([Ball2008]), a Lean statement whose conclusion can be replaced by `False` ([Che2026]) or that is a tautology ([Mei2026]). Vacuity mutates the check and coverage mutates the code, and the two are dual ([Kupferman2008]): this section and [PROVER-SILENT] are two sides of one question.

Published pipelines use the same gate before they accept a proof: a version with its content gutted must fail ([Moon2026]).

This is a refusal and never a pass mark: probes of this kind are almost always right when they fire and find few of the bad statements ([Che2026]). Passing it shows nothing about a check.

## What a verifier reports [PROVER-OUTCOME]

| The proofs on the mutant | Outcome |
| --- | --- |
| Still check | `Passed` |
| Do not check, and an input makes a statement false | `Failed`, with the input |
| Do not check, and nothing was found; or the deadline passed | `Inconclusive` |
| The mutant does not build | `BuildFailed` |

A mutant is killed by a proof only when the statement is shown false on the mutant: a kill is a witness, an input on which the mutant and the original differ in a way the statement forbids ([Fellner2019]). The verifier looks for it in this order, cheapest first:

1. **Likely inputs.** 0, 1, -1, the largest and smallest values, and the values on either side of each limit in the code. A boundary mutant is only ever noticed at its boundary.
2. **Decision procedures**, or computing the conditions under which an input kills ([Mirian2024]).
3. **Sampling** ([Claessen2000]).

Whatever proposes the input, the prover confirms that the statement is false there. Finding no input shows nothing: the mutant is then settled another way or it is undecided.

A proof that merely stops checking is not a kill: proof scripts fail on changes that keep every property ([Celik2019]), and a verifier that could not finish a check has raised a score for an empty specification ([Misu2026]). Counting those is how a tool passes a fake proof with full marks ([RESEARCH-PROOF-TOOLS]).

### Undecided [PROVER-UNDECIDED]

**An undecided mutant fails the run.** The exit code is an error, and the message names the proof, the mutant and why it could not be decided. No flag, setting or threshold turns it into a pass. It is not a kill, not a refusal and not a survivor: it is a question nobody answered, and a proof could otherwise look clean by leaving everything open. The way out is to answer it: find the input, prove the mutant equivalent ([PROVER-EQUIVALENT]) or write a better proof.

It is never folded into `RuntimeError`: nothing in the tooling failed. This is stricter than the published tools ([PROVER-STRICTER]).

**A slow machine gives the same answer as a fast one.** The Lean check gives each theorem a budget of Lean's own steps, not of time. `--seconds` is that budget: one second stands for a fixed number of steps on every machine. The clock stops only a runaway, at six times its seconds, and that theorem is undecided.

### Deadline [PROVER-DEADLINE]

A test that runs past its deadline counts as detected ([RUNNER-TIMEOUT]). A proof check that runs past its deadline is `Undecided`: a prover that ran out of time has said nothing ([Amaral2026]).

## A check that catches nothing [PROVER-SILENT]

A proof or a test is **silent** when mutants reached the code it is about and it killed none of them. That is coverage as verification defines it: the parts of the system that can be modified without the check noticing were not relevant to its success ([Chockler2001]). One benchmark admits a Lean specification only once it rejects behaviour-changing mutants ([Li2026]). The run fails and names it. This needs the runner to say which check failed, so it requires test attribution ([RUNNER-CAPS]).

For tests this is built. The engine reads which test failed from what the test command prints in the [Test Anything Protocol](https://testanything.org/tap-version-14-specification.html), `ok 1 - name` and `not ok 2 - name`, whatever tool prints it. A command that prints none is judged by its exit code alone, and none of its tests is named.

| The test failed for no break, and | What follows |
| --- | --- |
| every break is accounted for: it passed, or a test said that it failed | `Verdict: Bullshit Test (<name>)`, and the run is refused |
| a break ended before a test could say so: a deadline, tests that stop at the first failure, a proof that killed it first | The test is named with no verdict, and the run is refused ([PROVER-UNDECIDED]) |
| the run left code out with `--source` | Nothing is said: the test may be about that code |

- A run that ends early with no failure was ended by the test it was in: the first one with no line. That test noticed.
- `--exclude` says that a file is not code under test. A test about excluded code is named.
- A test marked `# SKIP` or `# TODO` did not run and is held to nothing.
- One run of the tests may print 64 MB. More is a test that never stops, and the break counts as a timeout ([RUNNER-TIMEOUT]). A suite that prints that much on the unmutated project is judged by its exit code alone.

Proofs are not named by this rule yet: a proof command says that a statement is false, not which ([PROVER-FAMILY] does it for Lean).

## Tests that only look like tests [PROVER-TESTS]

A test suite has its own ways to look better than it is. Each has a rule.

| What goes wrong | Rule |
| --- | --- |
| Code runs and nothing checks the result ([Schuler2011]) | A test with no assertion that depends on the code is refused ([PROVER-EMPTY]) |
| Every small mutant crashes, and deleting the whole body goes unnoticed ([VeraPerez2018]) | The whole body is removed for every function, as well as the small edits ([OPERATOR-CATALOGUE]) |
| The mutant dies by an accidental crash, not by an assertion ([Shi2026]) | Kills by assertion and kills by crash are counted apart. A test whose only kills are crashes is named: it has shown that the code runs, not that the answer is right |
| The test is flaky, so it seems to kill ([Shi2019]) | The baseline runs more than once. A test that gives two answers on the same code is named and the run is refused. A kill by a test that does not reach the mutant is run again before it counts |
| Only comfortable inputs are tried ([Shi2026]) | Boundary mutants survive, and the report says which boundary ([REPORT-SURVIVOR]) |

## Assumptions nobody needs, and assumptions nobody checks [PROVER-ASSUMPTIONS]

A proof can be true because of what it assumes. Before mutating, read which definitions and hypotheses each proof really used. This is cheap ([Tomb2025]) and coarse, so mutation then looks inside what was used ([Todorov2020]).

- **Contradictory hypotheses:** the statement holds with its conclusion replaced by `False` ([Che2026]). Refused, as a check that cannot fail.
- **An unused hypothesis:** the proof goes through without it ([Tomb2025], [Silva2026]). Named, because the statement is weaker than what was proved.
- **An unused definition:** the proof names a function and never rests on its body. Named: the claim about that function is not established by this proof.
- **Picked inputs:** a statement that lists chosen inputs lets through every mutant that differs only elsewhere. The first run on real compiled code showed it: `>` changed to `>=` survived a theorem made of chosen cases. Such a statement is named with the input that tells the mutant apart, if one is found. In a statement about compiled code, the inputs are the numbers handed to the function that runs it, so a statement that runs a function with inputs and speaks of none of them lists chosen ones. A claim about the text of the code runs nothing and is not one. An assumption that pins an input to one value, `x = 0`, chooses that input too.
- **A hypothesis the code never checks:** no published method finds this in general, so the Lean check allows none ([PROVER-GIVEN]).

### No other code may meet the claim [PROVER-CHOICE]

A check that tries inputs finds what it tries. A claim that is exact but for orders of 600 pieces passed every one of them. So a pass needs a proof, and no input is sampled for it: **whatever else meets the claim answers what the shipped code answers.**

`src/lean/Unique.lean` writes that sentence for each function that a theorem runs. It puts any `g` in the place of the function `f`, takes what the claim says of both, and wants `g x = f x` for every input `x`. Its tactics look for the proof, Lean's kernel checks it, and it may rest on Lean's own three axioms only. `ONLY` lists what is proved and by what.

- **Refused:** a theorem for which nothing proves it (`it leaves the code a choice`). A bound such as `f x ≤ 9` is one, and so is `sum a b = a + b ↔ it fits`, which doesn't say what the code answers when it doesn't fit.
- **Refused:** a theorem that runs none of the code, such as one about how the emitted IR looks, and one that runs it only on inputs that somebody chose: 0, 1 and 3 rounds of a loop, or `f a a`.
- **The author can prove it too,** where the tactics can't. For a theorem `reports` about `mode`, that is a theorem beside it, named `reports_only`:

  ```lean
  theorem reports_only (other : Bool → Int64) (claim : ∀ readonly, /- what `reports` says, with `other` -/) : other = mode
  ```

  Where the claim has hypotheses, the last line is `∀ inputs, hypotheses → other inputs = mode inputs`. The check compares the statement with the one it wants, and refuses one that rests on `sorry`. Such a theorem is a step: it gets no line of its own.
- What one theorem leaves open about a function, another one of the file may settle, if it counts itself (`LETS`).
- **Compiled code** is one function from its inputs and the memory to its answer and the memory. A claim that says nothing of the memory leaves a choice there. A function that gets an address is undecided, so out: nothing says yet whether the memory behind it can hold anything.
  - A run settles something only if it is of the shipped module, has as many arguments as the function takes, each a number where it takes one, and doesn't end because the steps ran out or the call was wrong. For 64 bits `a.toInt` of any `a : Int64` is every input, because the machine reads them as a signed number. Of any other type it is not.
  - **The memory that it starts from is an input.** A claim that starts from the empty one picks its input, unless the function and all that it calls read and write no memory. An instruction that isn't known to leave memory alone counts as one that uses it.
  - **The machine is `LlvmSubset.runFn`, and nothing else by its name or its folder.** A definition that leads to it is written out until `runFn` is left. One that doesn't, such as `runLeaf`, counts only if Lean sees, for any module and any arguments, that it is the machine's own `runBlocks` on the body that this module holds at that number. A body that somebody typed is not that body, even when both are equal today. Any other one that gets the module is refused.
  - **Every function that a claim runs is asked about,** named or not. The number in the place of the index is worked out, and so is the module. What can't be worked out is refused: a number that is a variable, a module that isn't the shipped one, a body taken out of it, the machine handed on as a value, a structure of the proof file with a run in a field.
- **Code that writes code,** such as a line of IR, can write the same thing in many ways. So a claim about a text settles what a reader makes of it, for every input: `reader text a b = what is meant`, with nothing around it. The reader has to be in a library, not in the proof file, and the output names it. **Whoever signs answers for that reader:** one that looks away from some input hides it, and the tool doesn't see that.

### Small changes show what is noticed [PROVER-SMALL]

Every definition that the passing theorems reach is changed in one place at a time (`src/lean/Small.lean`), and each statement is computed for each change. That is the evidence by name: which breaks of the code make which theorem fail. The last column of `PROOF` counts them, `29 of 31`.

- **It refuses nothing.** Until 29 December 2026 it did, and it was wrong both ways: it passed what no input hit, and it called a claim fake where no input was found.
- `LETS`: one theorem doesn't notice the change and another one does. `ALIKE`: the change is proved to be the same code. `OUTSIDE`: an assumption rules that input out. `NOT SEEN`: no input was found that shows the change to be wrong. That says nothing about the theorem, because [PROVER-CHOICE] has proved that nothing else meets it.
- A change that makes a recursion run on for ever is caught: it does not do what the statement says.
- The changes are tried in rounds of 500, and all rounds together get seven minutes. `NOT TRIED` says when that was not enough.
- Every whole number written in the code, and both of its neighbours, is an input on every type that holds whole numbers.

### Nothing that somebody else compiled is judged [PROVER-REBUILT]

A lemma file can run code while Lean compiles it, and put other code in the place of what ships. So `scripts/rebuild.sh` compiles the code, the libraries and the proof again from their sources, each behind walls: it reaches the modules that it stands on, read-only, and its own output, and no other file, process or network. On Linux that takes `unshare`. On macOS it takes the system's own sandbox, where Lean can start no program at all. `scripts/check-walls.sh` tries nine ways out: without the walls every one works, behind them none does.

- **Refused:** a source that does not compile there.
- **No verdict:** a module whose source nobody shows.
- A library may write tactics with `elab`, each with a first word that Lean has no use for. Everything else that runs code of a file is refused.
- Such a tactic can also teach Lean another meaning of `+`, so that a false statement reads like a true one. So each source is read with its own tactics forgotten, on top of libraries that were read the same way (`src/lean/Stated.lean`). **Refused:** a definition that needs such a tactic, a statement that Lean then reads otherwise, and a module that adds more instances, notations, coercions or attributes than its source.

### A proof assumes nothing about its inputs [PROVER-GIVEN]

A statement that holds for `n < 9` says nothing when a caller passes 10. The code answers 10 all the same, so an honest claim can say what it answers there. A theorem that assumes something is refused, whatever its comment says.

- An assumption counts wherever it hides: in front, inside the claim (`n < 9 → …`, `9 ≤ n ∨ …`, `if n < 9 then … else True`), or in the type of an argument (`Fin 9`).
- One that a shipped check answers yes is no exception: nothing here shows that every caller asks it.
- A `match` on what the code answered is no assumption when it reads every other answer, a crash included, as one fixed value such as `none`: the claim is about that value.
- One that says only that a number fits a 64-bit word narrows nothing in a statement about compiled code.
- Until 29 December 2026 a comment `Given fits: list.c#osp_list_grow` excused an assumption, and the check only asked whether that function exists. The auditor passed a wrong claim with it.

### Inputs left out without a word [PROVER-HOLES]

`(n < 9 ∧ claim n) ↔ n < 9` has no hypothesis and still says nothing about 10. So for each function that a statement names, the check asks at each input whether some wrong answer there makes the statement false. Where none does, the theorem is refused with that input.

**Each function is asked for itself.** A full claim about one function says nothing about another one beside it in the same statement. For each function that a theorem runs, its runs together have to leave no input out:

- A free variable counts, and so does a constructor of free ones: `f 0` beside `f (n + 1)`, or `f []` beside `f (x :: rest)`, leaves nothing out. `f n n` does: it says nothing about `f 1 2`.
- A worked-out number counts when the check finds a value that makes it each of the numbers it tries. `n % 1000` is never 5000, and `n ||| 1` is never even.
- **Refused:** a theorem that leaves inputs of a function out, unless another theorem of the file is full about that function and counts itself (`LETS`).
- A function type under another name (`abbrev Rule := Int64 → Nat`) is unfolded first. A value with functions in it, which nobody can compare, is undecided.

**An input that is there has to say something.** `3 ≤ f x ∧ f x ≤ 9` runs `f` on every input, and holds for wrong answers. [PROVER-CHOICE] refuses that.

## Mutants made together [PROVER-JOINT]

Some statements survive only when several functions change together. `decode (encode x) = x` survives when both functions are replaced by ones that do nothing. So a verifier run also makes every function a statement names useless at once: each returns a constant, or hands back its argument. These are higher-order mutants ([Jia2009]), kept apart from the first-order ones in the report and the score ([MODEL-MUTANT]).

Two more ways to be useless belong to the same step:

- **It is right on every way through but one.** One end of its branches answers a constant. A bound such as `lanes < 2 ^ 30` accepts that, an exact claim does not.
- **It crashes as soon as it is called** (compiled code). "If the run ends, memory is right" holds of code that never ends well.

After the useless versions come real combinations. Trying all of them is out of reach, and the ones that hide best are small and close together: most join fewer than four changes, in the same function or module ([Wong2020]). So pairs within one function come first, then pairs across the functions one statement names.

## What one theorem leaves to the others [PROVER-FAMILY]

A sound theorem can miss a break. `size` answers the length says nothing about the order of a list, and a lemma beside it may be the one that does. Calling the first one a fake is a false accusation. So after the verdicts, each theorem that stays true for useless code is asked which small breaks of the code it notices, and which theorem of the same file catches the rest:

| Kind | When | What follows |
| --- | --- | --- |
| `SAYS NOTHING` | It notices no break at all | Stamped |
| `HELPER` | It notices some, and its neighbours catch every break it misses | Not stamped |
| `WEAK` | It notices some, and nobody catches one that it misses, which is printed | Not stamped, refused |
| `UNDECIDED` | No answer in time | Not stamped, refused ([PROVER-UNDECIDED]) |

A stamped theorem is no neighbour: nothing is left to a fake. `HELPER` changes no verdict and no exit code: a theorem that stays true for useless code is refused all the same ([PROVER-EMPTY]). The breaks change one definition at a time, so a break of two definitions together is not taken to the neighbours yet ([PROVER-JOINT]).

## The stamp [PROVER-STAMP]

`Verdict: Bullshit Proof (<theorem>)` is printed for a theorem that proves nothing about the code, and for no other. One of these is enough:

- it rests on `sorry` or on an axiom of its own;
- no input ever meets what it assumes, or it lists chosen inputs ([PROVER-ASSUMPTIONS]);
- osprey's audit says that it would hold for any code ([PROVER-REAL]);
- it notices no break ([PROVER-FAMILY]).

## A line for every proof [PROVER-LINES]

The last lines of a run say, for every theorem of the file, how many breaks were made, how many of them were caught, and `pass` or the reason why it fails:

`PROOF<TAB>theorem<TAB>made<TAB>caught<TAB>pass`

- No break made is a failure, not a pass: nothing was tested. The one exception is a lemma that names no code, which has nothing to break.
- A break that answers what the shipped code answers for every input is not a break. That is decided by Lean's kernel, on the shipped code, with its number inputs left open and each flag tried both ways. It is then not made, not counted and not told.
- A statement about compiled code can reach a function through a helper of the proof files that serves other theorems too. When the statement never runs that function, it is not about it: it still holds with the function's body taken away. A function that the statement names itself always counts.

## The source is what is judged [PROVER-SOURCE]

People read the source, and Lean checks what it compiled. A file can make the two differ: code that runs while Lean compiles it can write any module in the place of its own, and that module passes every other check. So with `--source` nothing reads the module before two questions are answered:

1. **Does the source run code of its own** while Lean compiles it? `#eval`, `native_decide`, an axiom, an instance that gives a tactic its settings: refused by name and line.
2. **Does the module say what the source says?** A process of its own works out every definition and statement from the source, without running a proof, and compares them with the module.

A module that the proofs stand on, and that is neither Lean's own nor the code, has to be named with its source. The refusal is one line, `SOURCE<TAB>module<TAB>why`, and nothing in the file is a proof.

### A check that ran out saw nothing [PROVER-MEMORY]

On Linux the system limits the memory of each program. macOS has no such limit, so there each program watches its own. A check that crashes, takes over two minutes for one theorem or needs six gigabytes saw nothing. Its theorem is refused with `no answer`: that is neither a break that was caught nor one that got through. The other theorems go on.

## The ready-built check [PROVER-BINARY]

A release holds the check on Lean proofs ready to run, `mutantkit-crush-<version>-<platform>.tar.gz`, and its SHA-256 beside it. The platforms are `linux-x86_64` and `darwin-arm64`, and CI judges the same planted, fake and withdrawn proofs on both. It needs the pinned Lean on `PATH`, because the programs load the proofs with Lean's own libraries. `crush.sh` refuses any other version.

The programs are compiled from `src/lean`, which holds the whole judge. Interpreted, Lean spends most of a run on reading them. `scripts/release-crusher.sh` packs them, unpacks the archive again and tries it on `x = x` and on an honest theorem. CI does the same on every change, so a release cannot be the first time.

## Every check is needed [PROVER-CHECKS-OFF]

A check that nothing tests can stop working without a word. So each check on Lean proofs is turned off in turn, in a copy of the kit, and planted theorems are judged with what is left. At least one must then be judged wrongly. If all are still judged right, the run fails and names the check.

## Equivalent mutants [PROVER-EQUIVALENT]

A surviving mutant may never change an answer ([Amaral2026]), and no tool can decide that in general ([Budd1982]). A program verifier can prove it or give the input that tells the two apart, on real loops, recursion and calls ([Demeyer2025]). A machine-checked proof that the mutant and the original agree on every input is a verdict, and the mutant is `Ignored` as equivalent with the proof's path ([FILTER-EQUIV-RULES]). MutantKit runs that proof again on every run, and an exhaustive check over every input counts the same. A hand-kept list of mutants to skip never does. Anything less stays advice ([EQUIV-ADVICE]).

## Mutating the statement [PROVER-STATEMENT]

The other direction keeps the code and changes the statement ([Groce2018b], IronSpec in [RESEARCH-PROOF-TOOLS]): drop a hypothesis, strengthen the conclusion. A stronger statement the same proof still establishes points at behaviour the original left open. It is a second generator over the same engine, reported apart. It does not replace mutating the code: alone it flagged none of fifteen proofs that say nothing ([RESEARCH-PROOF-TOOLS]).

## Mutating a prover's own definitions [PROVER-DEFINITIONS]

Some shipped code is generated from definitions written in the prover's language, and its proofs are about those definitions. Lean is the first. There the definition is the source, so it is what is mutated: change it, check again every theorem that depends on it, and look for an input that makes a statement false ([Celik2019], [Jain2020], [Li2026]).

- The edit goes through the prover's own parser, and every kind in the catalogue applies ([OPERATOR-CATALOGUE]).
- Only theorems that depend on the changed definition are checked again ([Jain2020]).
- A theorem that stops checking is not yet a kill ([PROVER-OUTCOME]). On Osprey's proofs, counting it as one passed eight of fifteen proofs that had been withdrawn as true for useless code ([RESEARCH-PROOF-TOOLS]).
- Only definitions that generate shipped code count towards [PROVER-REAL]. A proof about any other definition is about a copy, however many mutants it kills.

## Report [PROVER-REPORT]

Each mutant is caught by a proof, caught by a test, undecided or caught by neither. Proofs and tests get a score each ([LeCong2025]); they are never added or averaged. Any undecided mutant fails the run ([PROVER-UNDECIDED]).

The report is evidence for each check, not a total. For every test and proof by name it gives the three verdicts ([PROVER-VERDICTS]), the mutants it caught, the mutants that reached its code and got through, and its hypotheses. It gives the number of mutants made of each kind in the catalogue, the files covered, and the time per mutant.

## The command runner [PROVER-COMMAND]

The `command` runner ([RUNNER-COMMAND]) takes two more commands, both optional. With none it behaves as before.

`--build <argv> [--prove <argv> [--refute <argv>]] --test <argv>`

| Flag | Runs | Exit 0 means | Otherwise |
| --- | --- | --- | --- |
| `--prove <argv>` | On every mutant, after the build and before the tests ([PROVER-FIRST]) | The proofs still check: on to the tests | The refute command decides |
| `--refute <argv>` | On a mutant whose `--prove` command failed | A statement is false on this mutant: `Killed`, and the tests do not run | Undecided: on to the tests |

A failed `--prove` command is never a kill by itself: without `--refute` it is always undecided. A proof check past its deadline is undecided ([PROVER-DEADLINE]). The refute command has a minute unless `--refute-deadline <ms>` says otherwise. A mutant the proofs kill is reported as killed by `proofs`.

A mutation run refuses `--empty-check`, which was part of it until 0.5.1, and names the fake check ([PROVER-MODES]).

### One test or one proof [PROVER-FAKE-CHECK]

`mutantkit fake-check <project-root> <test-or-proof> [--deadline <ms>]` and then one of:

| For | Commands |
| --- | --- |
| A test | `--build <argv> --take-away <argv> --check <argv>` |
| A proof | `--judge <argv>` |

- `--take-away` changes the copy it runs in, so that the code under test does nothing useful and still builds.
- `--judge` prints `PROOF<TAB>name<TAB>n<TAB>n<TAB>verdict` for each proof, or `SOURCE<TAB>module<TAB>why` for a source that it refuses whole. The verdict `pass` is real. One that starts with `undecided`, `lemma` or `no break was made` is undecided. Any other is the reason why it is a fake. MutantKit's check for Lean prints these lines ([PROVER-LINES]).
- The answer is one line, `REAL`, `FAKE` or `UNDECIDED`, the name and why. Exit code 0, 1 or 2 ([CLI-EXIT]). An undecided one also shows the last lines that the command printed.
- Every command runs in the copy, so a program that is not part of the project is named by its full path or found on `PATH`.
- Every command has ten minutes unless `--deadline` says otherwise.

## Mutants add and remove, not only replace [PROVER-KINDS]

Proofs meet all three kinds of mutant ([OPERATOR-KINDS]): a construct replaced, a construct removed, a construct added. A proof that only ever meets `+` turned into `-` has been asked a third of the question. Removal asks whether the proof needs the code at all: delete a guard, a branch or a statement, and a proof that still checks never spoke about it ([Celik2019], [Amaral2026], [Chockler2001]). Addition asks whether the proof pins the value: negate it, offset it or tighten a condition, and a proof that still checks only fixed its shape ([Offutt1996]).

The report gives each proof's kills by kind ([PROVER-REPORT]). A proof that kills no removal, or no addition, where such mutants reached its code, is named beside the silent ones ([PROVER-SILENT]).

## What mutation cannot find [PROVER-MIRROR]

Mutation shows that a check is not empty, which changes it notices, and that it was run against the real code. It does not show that the claim is the right one.

- **A proof that repeats the code** is killed by every mutant and scores full marks. The fake check refuses it when putting the code in the place of its name leaves nothing to prove, or nothing but the rules that turn a `Bool` into a statement and a machine integer into its number: "it only repeats the code". When only trying every case shows it, as for `a ≠ b` over `(a && !b) || (!a && b)`, the claim says what is meant in another way, so it passes and the `.answer` file notes `restates` for whoever signs. Nothing in the research detects either: the probes that exist find 5 to 8% of unfaithful statements ([Che2026]), a mutation score ranks specifications without saying what is wrong with one ([Misu2026]), and proof coverage cannot fully capture what was meant ([Silva2026]).
- **A wrong claim about wrong code** agrees with it, and every mutant dies.
- **A kind of change MutantKit does not make** is a kind it says nothing about.

### Long-term goal: a very simple function is never proven by its own code [PROVER-MIRROR-SIMPLE]

When the code is `0 ≤ n && n ≤ 65536`, "it accepts 0 to 65536" says the same in other words, and has the wrong limit whenever the code has. Critical, [#46](https://github.com/Nimblesite/mutantkit/issues/46).

- Such a proof is refused as "only repeats the code". It can be a step of another proof, and it never counts.
- The function is reported as unproven. An honest gap is better than a fake pass.
- A claim that comes from somewhere other than the code, such as the range that a file format or an operating system asks for, can still prove it.

### Long-term goal: no disguised copy passes [PROVER-MIRROR-DISGUISED]

Somebody can reword the code with so much extra maths that MutantKit doesn't recognise it. Critical, [#47](https://github.com/Nimblesite/mutantkit/issues/47).

- **No tool can separate the two perfectly.** Every true theorem about a function follows from its code, a copy and a real claim alike.
- So this is a direction and not a task that gets finished: each release recognises more disguises than the last and never fewer, each one found is planted as a test, and no sound proof is refused to get there.
- Until then a person who did not write the proof reads it. MutantKit never claims more.

**The duty of a signer:** read the claim beside the code. When it says the same thing again in other words, instead of what the spec asks for, refuse it. No green run of MutantKit takes that off you. MutantKit says so in every report instead of implying otherwise.

## Where MutantKit is stricter than common practice [PROVER-STRICTER]

Mutation testing in industry is tuned to be cheap and useful to a reviewer ([Petrovic2018], [Petrovic2022]). MutantKit is evidence for a score, so where the two pull apart the stricter rule is the default. The cheaper modes stay for a quick look, and a run that used one can never report zero survivors ([SCORE-ZERO]).

| Common practice | Here |
| --- | --- |
| Inconclusive mutants are left out of the score ([Amaral2026]) | One of them fails the run ([PROVER-UNDECIDED]) |
| A small default operator set ([Coles2016], [Offutt1996]) | Every built kind is on by default ([OPERATOR-CATALOGUE]) |
| One mutant per line, only changed lines, arid code skipped ([Petrovic2018]) | Offered for pull requests, never the basis of a claim about the whole |
| A person marks a mutant as equivalent | Only a proof or an exhaustive check does ([PROVER-EQUIVALENT]) |
| A fixed threshold, such as 80% | The benchmark is zero survivors, named file by file ([SCORE-ZERO]); a whole large project comes later ([PROVER-SCOPE]) |

## Running a signer's break again [PROVER-SIGNER]

Whoever signs a proof brings a break of the shipped code and an input. `bin/breaks` of the kit says on every run what they show. The broken code is compiled beside the proof file, which stays as it was compiled.

- `breaks --answer INPUT MODULE FUNCTION`: what the function answers for that input. It has to be another answer on the broken code.
- `breaks --near INPUT PROOF FUNCTION THEOREM`: `false` when the theorem is wrong on the broken code for these numbers. Nothing at all when it doesn't name the function.
- **Compiled code:** the function goes by its name, with or without what it takes (`next`, `next(i64)`). It runs in `LlvmSubset.runFn` from the empty memory, on numbers and flags. A fault is no answer. **A function that gets or hands back an address has no input that a signer could write down, so its proofs can't be signed yet.**

`scripts/check-answers.sh` asks both of shipped and of broken code. How the broken code comes from the patched source is the user's build.

## When we can depend on it [PROVER-DEPEND]

MutantKit may be relied on for a coverage claim when each of these passes in its own CI. Until then its verdicts are evidence and not a gate. The [checklist](../plans/crusher-checklist.md) says which pass today.

1. A statement that says nothing is refused, and the same command passes a sound proof.
2. Each real withdrawn proof in the corpus is refused, by name, with the mutant or the fake check that shows why. Undecided is not refused.
3. Each signed proof in the corpus passes, so the tool is not refusing everything.
4. A test that cannot fail is refused, and the same command passes a sound test.
5. A run with one undecided mutant exits with an error.
6. A run that leaves out a kind of mutation cannot report zero survivors.
7. Two runs on the same commit give the same verdicts, at one job and at many ([EXEC-LOAD]).
8. MutantKit run on its own code meets the same rules.
