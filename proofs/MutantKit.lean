/-!
# MutantKit's rules, proved [PROOF-ENGINE]

Lean checks every theorem here; `scripts/check-proofs.sh` runs it and a failed proof fails the build.

These are proofs about the formulas of the specification, written to mirror the Osprey code line for line
(`score.ospml`, `runner_command.ospml`, `alone.ospml`). Until Osprey can prove a package's own functions
(osprey#775) nothing ties this file to the compiled code, so the end-to-end tests pin the same properties.
Only Lean's core library is used: no Mathlib.
-/
namespace MutantKit

/-! ## Status and outcome [RUNNER-OUTCOME] [SCORE-HONEST] -/

inductive Status where
  | killed | timeout | survived | noCoverage | undecided | compileError | runtimeError | ignored
  deriving DecidableEq, Repr

/-- What a runner reports. -/
inductive Outcome where
  | passed | failed | buildFailed | crashed
  deriving DecidableEq, Repr

/-- `outcomeStatus` in `score.ospml`. -/
def outcomeStatus : Outcome → Status
  | .passed => .survived
  | .failed => .killed
  | .buildFailed => .compileError
  | .crashed => .runtimeError

/-- A mutant is killed only when its tests ran and failed. -/
theorem killed_only_when_tests_failed (o : Outcome) : outcomeStatus o = .killed ↔ o = .failed := by
  cases o <;> simp [outcomeStatus]

/-- A tooling failure (a build that failed, a runner that crashed) is never a kill. -/
theorem tooling_failure_is_never_a_kill (o : Outcome) (h : o = .buildFailed ∨ o = .crashed) :
    outcomeStatus o ≠ .killed := by
  rcases h with h | h <;> simp [h, outcomeStatus]

/-- A tooling failure is never in the score at all. -/
theorem tooling_failure_is_never_detected (o : Outcome) (h : o = .buildFailed ∨ o = .crashed) :
    outcomeStatus o ≠ .killed ∧ outcomeStatus o ≠ .timeout := by
  rcases h with h | h <;> simp [h, outcomeStatus]

/-- How one command ended under Osprey's native `spawnArgv` / `awaitProcess` (`runner_command.ospml`, [RUNNER-COMMAND-EXEC]). -/
inductive CommandEnd where
  | exited (code : Int)
  | timedOut (millis : Nat)
  | died
  deriving DecidableEq, Repr

/-- `commandEndFromCode` in `runner_command.ospml`: `awaitProcess` returns `0..255` for normal exit and `-N` for
POSIX signal `N`, so normal exit codes (including `128 + N`) never collide with signal deaths [RUNNER-COMMAND-EXEC]. -/
def commandEndFromCode (rc : Int) : CommandEnd :=
  if rc ≥ 0 then .exited rc else .died

/-- Normal exit codes (`rc ≥ 0`, including `128 + N`) always map to `exited`, never colliding with signal deaths. -/
theorem command_end_nonneg_is_exited (rc : Int) (h : rc ≥ 0) :
    commandEndFromCode rc = .exited rc := by
  simp [commandEndFromCode, h]

/-- Signal deaths (`-sig` for `sig > 0`) always map to `died`, never colliding with normal exit codes. -/
theorem command_end_signal_is_died (sig : Nat) (h : sig > 0) :
    commandEndFromCode (-(sig : Int)) = .died := by
  have hne : sig ≠ 0 := by omega
  simp [commandEndFromCode, hne]

/-- `judgeTest` in `runner_command.ospml`: after a green build, non-zero exit is `killed`, a deadline is
`timeout`, and any signal death or spawn error (`died`) is `runtimeError` (no OS-specific signal numbers
are hardcoded in the engine) [RUNNER-OUTCOME] [SCORE-HONEST]. -/
def judgeTest : CommandEnd → Status
  | .exited code => outcomeStatus (if code == 0 then .passed else .failed)
  | .timedOut _ => .timeout
  | .died => outcomeStatus .crashed

/-- Any POSIX signal death reported as `-sig` (`sig > 0`) in tests is `runtimeError`, never `killed` or `survived`. -/
theorem signal_code_in_test_is_runtime_error (sig : Nat) (h : sig > 0) :
    judgeTest (commandEndFromCode (-(sig : Int))) = .runtimeError := by
  rw [command_end_signal_is_died sig h]
  rfl

/-- `afterBuildStage` in `runner_command.ospml` when the build stops before tests run: no build failure or crash
is ever a kill or timeout. -/
def judgeBuildStopped : CommandEnd → Status
  | .exited _ => outcomeStatus .buildFailed
  | .timedOut _ => outcomeStatus .buildFailed
  | .died => outcomeStatus .crashed

/-- Any signal death, spawn, helper or parent-death failure (`died`) in tests is `runtimeError`, never detected
[RUNNER-OUTCOME] [SCORE-HONEST]. -/
theorem died_test_is_runtime_error :
    judgeTest .died = .runtimeError ∧ judgeTest .died ≠ .killed ∧ judgeTest .died ≠ .timeout := by
  simp [judgeTest, outcomeStatus]

/-- A test process that exits cleanly is `survived`; non-zero exit is `killed`. -/
theorem exited_test_verdict (code : Int) :
    (code = 0 → judgeTest (.exited code) = .survived) ∧
      (code ≠ 0 → judgeTest (.exited code) = .killed) := by
  constructor <;> intro h <;> simp [judgeTest, h, outcomeStatus]

/-- A build that fails, times out or dies by any signal is never a kill or timeout. -/
theorem build_stopped_is_never_detected (c : CommandEnd) :
    judgeBuildStopped c ≠ .killed ∧ judgeBuildStopped c ≠ .timeout := by
  cases c <;> simp [judgeBuildStopped, outcomeStatus]

/-! ## Score [SCORE-DEFINITION] [SCORE-INVALID] -/

/-- `countKey` in `score.ospml`. -/
def count (s : Status) (rs : List Status) : Nat := (rs.filter (· = s)).length

def detected (rs : List Status) : Nat := count .killed rs + count .timeout rs

/-- detected + survived + no coverage: the denominator of the mutation score. -/
def valid (rs : List Status) : Nat := detected rs + count .survived rs + count .noCoverage rs

/-- detected + survived: the denominator of the covered score. -/
def covered (rs : List Status) : Nat := detected rs + count .survived rs

/-- The score as a whole percentage, rounded down; `none` when the denominator is zero. -/
def percent (num den : Nat) : Option Nat := if den = 0 then none else some (num * 100 / den)

def mutationScore (rs : List Status) : Option Nat := percent (detected rs) (valid rs)
def coveredScore (rs : List Status) : Option Nat := percent (detected rs) (covered rs)

/-- Every mutant has exactly one of the eight statuses: the counts add up to the mutants. -/
theorem statuses_partition (rs : List Status) :
    count .killed rs + count .timeout rs + count .survived rs + count .noCoverage rs + count .undecided rs
      + count .compileError rs + count .runtimeError rs + count .ignored rs = rs.length := by
  induction rs with
  | nil => simp [count]
  | cons r rs ih => cases r <;> simp [count, List.filter] at ih ⊢ <;> omega

/-- A percentage of a part of a whole is never above 100. -/
theorem percent_le_100 (num den p : Nat) (hle : num ≤ den) (h : percent num den = some p) : p ≤ 100 := by
  unfold percent at h
  split at h
  · cases h
  · cases h
    exact Nat.div_le_of_le_mul (by omega)

theorem mutationScore_le_100 (rs : List Status) (p : Nat) (h : mutationScore rs = some p) : p ≤ 100 :=
  percent_le_100 _ _ p (by unfold valid; omega) h

theorem coveredScore_le_100 (rs : List Status) (p : Nat) (h : coveredScore rs = some p) : p ≤ 100 :=
  percent_le_100 _ _ p (by unfold covered; omega) h

/-- A status that is not in the score [SCORE-INVALID]. -/
def uncounted : Status → Prop
  | .undecided | .compileError | .runtimeError | .ignored => True
  | _ => False

/-- Adding a mutant that is not in the score moves neither score. -/
theorem uncounted_moves_no_score (s : Status) (rs : List Status) (h : uncounted s) :
    mutationScore (s :: rs) = mutationScore rs ∧ coveredScore (s :: rs) = coveredScore rs := by
  cases s <;> simp [uncounted] at h <;>
    simp [mutationScore, coveredScore, valid, covered, detected, count, List.filter]

/-- No mutant detected means a score of 0, never an absent or a perfect one, when any mutant is valid. -/
theorem nothing_detected_scores_zero (rs : List Status) (h0 : detected rs = 0) (hv : valid rs ≠ 0) :
    mutationScore rs = some 0 := by
  simp [mutationScore, percent, hv, h0]

/-- Attempted mutants: every mutant that was not `Ignored` (`attemptedOf` in `score.ospml`). -/
def attempted (rs : List Status) : Nat := rs.length - count .ignored rs

/-- More than 1% of attempted mutants in `RuntimeError` fails the run (`runtimeErrorsHonest`). -/
def runtimeErrorsHonest (rs : List Status) : Bool := count .runtimeError rs * 100 ≤ attempted rs

/-- More than `maxCompileErrorPercent`% of attempted mutants in `CompileError` fails the run
(`compileErrorsHonest` in `score.ospml`, [SCORE-HONEST] [Papadakis2019]). -/
def compileErrorsHonest (rs : List Status) (maxCompileErrorPercent : Nat) : Bool :=
  count .compileError rs * 100 ≤ maxCompileErrorPercent * attempted rs

/-- `nothingUndecided` in `score.ospml`: one undecided mutant fails the run [PROVER-UNDECIDED]. -/
def nothingUndecided (rs : List Status) : Bool := count .undecided rs == 0

/-- `scoreIsHonest` in `score.ospml`: both `RuntimeError` and `CompileError` shares stay within their limits, and
no mutant is undecided. -/
def honest (rs : List Status) (maxCompileErrorPercent : Nat := 25) : Bool :=
  runtimeErrorsHonest rs && compileErrorsHonest rs maxCompileErrorPercent && nothingUndecided rs

/-- Any undecided mutant fails the run, for every compile-error limit: no setting passes it [PROVER-UNDECIDED]. -/
theorem any_undecided_is_dishonest (rs : List Status) (maxP : Nat) (h : 0 < count .undecided rs) :
    honest rs maxP = false := by
  have hu : nothingUndecided rs = false := by
    simp [nothingUndecided]
    omega
  simp [honest, hu]

/-- A run with no runtime error, no compile error and nothing undecided is always honest, for any compile-error limit. -/
theorem no_errors_is_honest (rs : List Status) (maxP : Nat)
    (hr : count .runtimeError rs = 0) (hc : count .compileError rs = 0) (hu : count .undecided rs = 0) :
    honest rs maxP = true := by
  simp [honest, runtimeErrorsHonest, compileErrorsHonest, nothingUndecided, hr, hc, hu]

/-- An all-`CompileError` attempted run (with at least one `CompileError`) fails honesty for every limit below 100%. -/
theorem all_compile_error_is_dishonest (rs : List Status) (maxP : Nat)
    (hlim : maxP < 100) (hpos : 0 < count .compileError rs)
    (hall : attempted rs = count .compileError rs) :
    honest rs maxP = false := by
  have hlt : maxP * attempted rs < count .compileError rs * 100 := by
    rw [hall]
    have : maxP * count .compileError rs < 100 * count .compileError rs := Nat.mul_lt_mul_of_pos_right hlim hpos
    omega
  have hce : compileErrorsHonest rs maxP = false := by
    simp [compileErrorsHonest]
    omega
  simp [honest, hce]

/-- Adding `Ignored` mutants can never turn a dishonest `CompileError` share into an honest one. -/
theorem ignored_never_hides_compile_errors (rs : List Status) (maxP : Nat) :
    compileErrorsHonest (.ignored :: rs) maxP = compileErrorsHonest rs maxP := by
  have ha : attempted (.ignored :: rs) = attempted rs := by
    simp [attempted, count, List.filter]
  simp [compileErrorsHonest, count, List.filter, ha]

/-- Adding `Ignored` mutants can never turn a dishonest `RuntimeError` share into an honest one [SCORE-HONEST]. -/
theorem ignored_never_hides_runtime_errors (rs : List Status) :
    runtimeErrorsHonest (.ignored :: rs) = runtimeErrorsHonest rs := by
  have ha : attempted (.ignored :: rs) = attempted rs := by
    simp [attempted, count, List.filter]
  simp [runtimeErrorsHonest, count, List.filter, ha]

/-- An all-`RuntimeError` attempted run (with at least one `RuntimeError`) always fails honesty [SCORE-HONEST]. -/
theorem all_runtime_error_is_dishonest (rs : List Status) (maxP : Nat)
    (hpos : 0 < count .runtimeError rs) (hall : attempted rs = count .runtimeError rs) :
    honest rs maxP = false := by
  have hre : runtimeErrorsHonest rs = false := by
    simp [runtimeErrorsHonest]
    omega
  simp [honest, hre]

/-! ## Deadline [RUNNER-TIMEOUT] -/

/-- `deadlineFor` in `runner_command.ospml`: baseline × factor% rounded up, plus slack, never 0. -/
def deadline (factor slack base : Nat) : Nat := max 1 ((base * factor + 99) / 100 + slack)

/-- Every mutant has a deadline: 0 would mean none. -/
theorem deadline_pos (factor slack base : Nat) : 1 ≤ deadline factor slack base := by
  unfold deadline; omega

/-- With a factor of 100% or more, a mutant gets at least the time the unmutated project took. -/
theorem deadline_ge_baseline (factor slack base : Nat) (h : 100 ≤ factor) : base ≤ deadline factor slack base := by
  have h1 : base * 100 ≤ base * factor + 99 := Nat.le_trans (Nat.mul_le_mul_left base h) (Nat.le_add_right _ _)
  have h2 : base ≤ (base * factor + 99) / 100 := (Nat.le_div_iff_mul_le (by decide)).mpr h1
  unfold deadline; omega

/-- A slower baseline never gives a shorter deadline. -/
theorem deadline_mono (factor slack b1 b2 : Nat) (h : b1 ≤ b2) : deadline factor slack b1 ≤ deadline factor slack b2 := by
  have h1 : (b1 * factor + 99) / 100 ≤ (b2 * factor + 99) / 100 :=
    Nat.div_le_div_right (Nat.add_le_add_right (Nat.mul_le_mul_right factor h) 99)
  unfold deadline; omega

/-- Within the limits the arguments are held to (`run_args.ospml`: a day in milliseconds, a factor of
100000%), the deadline's arithmetic stays far below 2^63, so the wrapping operators never wrap. -/
theorem deadline_never_wraps (factor slack base : Nat) (hf : factor ≤ 100000) (hs : slack ≤ 86400000)
    (hb : base ≤ 86400000) : base * factor + 99 + slack < 2 ^ 63 := by
  have h : base * factor ≤ 86400000 * 100000 := Nat.mul_le_mul hb hf
  omega

/-! ## Load is never a kill [EXEC-LOAD] -/

/-- `slowShaped` in `alone.ospml`: any timeout, runner crash or compile error reached beside another mutant
may be caused by contention or load and must be judged again alone [EXEC-LOAD] [SCORE-HONEST]. -/
def slowShaped (s : Status) : Bool :=
  match s with
  | .timeout | .runtimeError | .compileError => true
  | _ => false

/-- `flushReady`: a verdict reached beside other mutants is recorded only when slowness/load cannot produce it. -/
def recordedBeside (s : Status) : Bool := !slowShaped s

/-- `longerDeadlines`: the deadline a mutant is judged alone under. -/
def aloneDeadline (first again : Nat) : Nat := max first again

/-- No timeout, runner crash or compile error reached beside another mutant is ever recorded. -/
theorem slow_verdict_beside_is_never_recorded (s : Status) (h : recordedBeside s = true) :
    s ≠ .timeout ∧ s ≠ .runtimeError ∧ s ≠ .compileError := by
  cases s <;> simp [recordedBeside, slowShaped] at h ⊢

/-- A kill or survival is never held back: only load-shaped verdicts are judged again. -/
theorem kill_and_survival_stand :
    recordedBeside .killed = true ∧ recordedBeside .survived = true := by
  simp [recordedBeside, slowShaped]

/-- A mutant judged alone never has less time than it had beside the others. -/
theorem alone_deadline_never_shorter (first again : Nat) : first ≤ aloneDeadline first again := by
  unfold aloneDeadline; omega

/-- `nextCrashCount` in `workers.ospml`: a runner crash increments the retirement streak only when judged alone
(`beside = false`) and the edit ran; concurrent crashes never retire a worker before alone judging [EXEC-WORKERS]
[EXEC-LOAD]. -/
def nextCrashCount (beside ran crashed : Bool) (crashes : Nat) : Nat :=
  if beside || !ran then crashes
  else if crashed then crashes + 1
  else 0

/-- No concurrent `RuntimeError` ever advances a worker's crash streak or retires a worker [EXEC-LOAD] [EXEC-WORKERS]. -/
theorem concurrent_crash_never_retires (ran crashed : Bool) (crashes : Nat) (h : crashes < 2) :
    nextCrashCount true ran crashed crashes < 2 := by
  simp [nextCrashCount, h]

/-- Two consecutive alone runner crashes retire the worker, while any healthy alone verdict resets the streak
[EXEC-WORKERS]. -/
theorem alone_crashes_retire_and_healthy_resets (crashes : Nat) :
    nextCrashCount false true true (nextCrashCount false true true 0) = 2 ∧
      nextCrashCount false true false crashes = 0 := by
  simp [nextCrashCount]

/-- `provePool` in `alone.ospml`: halve the worker count while more than one copy fails side by side, down to 1. -/
def proveCount (safe : Nat → Bool) (n : Nat) : Nat :=
  if h : n ≤ 1 then 1
  else if safe n then n
  else proveCount safe (n / 2)
termination_by n
decreasing_by omega

/-- Proving concurrency always leaves at least one worker. -/
theorem proveCount_pos (safe : Nat → Bool) (n : Nat) : 1 ≤ proveCount safe n := by
  fun_induction proveCount safe n with
  | case1 => omega
  | case2 => omega
  | case3 _ _ _ ih => exact ih

/-- Proving concurrency never runs more workers than requested (when at least 1 was requested). -/
theorem proveCount_le (safe : Nat → Bool) (n : Nat) (h : 1 ≤ n) : proveCount safe n ≤ n := by
  fun_induction proveCount safe n with
  | case1 => omega
  | case2 => omega
  | case3 n h1 _ ih =>
    have hpos : 1 ≤ n / 2 := by omega
    have hle := ih hpos
    omega

/-- No mutant is ever judged with a worker count above 1 that failed the side-by-side unmutated baseline. -/
theorem proveCount_safe_or_one (safe : Nat → Bool) (n : Nat) :
    proveCount safe n = 1 ∨ safe (proveCount safe n) = true := by
  fun_induction proveCount safe n with
  | case1 => left; rfl
  | case2 _ _ hs => right; exact hs
  | case3 _ _ _ ih => exact ih

/-- `slowestLoaded` in `alone.ospml`: the slowest build or test time across the active loaded copies. -/
def maxLoaded (times : List Nat) : Nat := times.foldl max 0

private theorem foldl_max_ge_init (xs : List Nat) (acc : Nat) : acc ≤ xs.foldl max acc := by
  induction xs generalizing acc with
  | nil => exact Nat.le_refl acc
  | cons x xs ih =>
    simp only [List.foldl]
    exact Nat.le_trans (Nat.le_max_left acc x) (ih (max acc x))

private theorem foldl_max_ge_mem (xs : List Nat) (acc t : Nat) (h : t ∈ xs) : t ≤ xs.foldl max acc := by
  induction xs generalizing acc with
  | nil => cases h
  | cons x xs ih =>
    simp only [List.foldl]
    cases List.mem_cons.mp h with
    | inl heq =>
      subst heq
      exact Nat.le_trans (Nat.le_max_right acc t) (foldl_max_ge_init xs (max acc t))
    | inr hmem => exact ih (max acc x) hmem

/-- Every loaded worker's time is bounded by the slowest loaded run. -/
theorem maxLoaded_ge_mem (times : List Nat) (t : Nat) (h : t ∈ times) : t ≤ maxLoaded times :=
  foldl_max_ge_mem times 0 t h

/-- Mutant deadlines from the slowest loaded copy are never shorter than any individual loaded copy's deadline. -/
theorem loaded_deadline_ge_every (factor slack : Nat) (times : List Nat) (t : Nat) (h : t ∈ times) :
    deadline factor slack t ≤ deadline factor slack (maxLoaded times) :=
  deadline_mono factor slack t (maxLoaded times) (maxLoaded_ge_mem times t h)

/-- Combined with `longerDeadlines`, the pool's deadlines are never shorter than either the initial baseline
or any loaded worker copy's deadline (even after halving warms a copy) [EXEC-LOAD]. -/
theorem pool_deadline_ge_initial_and_loaded (factor slack init : Nat) (times : List Nat) (t : Nat) (h : t ∈ times) :
    deadline factor slack init ≤ aloneDeadline (deadline factor slack init) (deadline factor slack (maxLoaded times)) ∧
      deadline factor slack t ≤ aloneDeadline (deadline factor slack init) (deadline factor slack (maxLoaded times)) := by
  have h1 := alone_deadline_never_shorter (deadline factor slack init) (deadline factor slack (maxLoaded times))
  have h2 := loaded_deadline_ge_every factor slack times t h
  unfold aloneDeadline at h1 ⊢
  omega

/-- `mutantBudget` in `workers.ospml`: per-mutant fiber ceiling covering build + test deadlines plus drift hashing
overhead for `totalBytes` of discovered source files, capped at one week (604800000 ms) [EXEC-WORKERS]. -/
def mutantBudget (buildMs testMs totalBytes : Nat) : Nat :=
  min (buildMs + testMs + 15000 + totalBytes / 1024) 604800000

/-- Every per-mutant fiber budget is strictly positive (at least 15 seconds). -/
theorem mutantBudget_pos (buildMs testMs totalBytes : Nat) :
    15000 ≤ mutantBudget buildMs testMs totalBytes := by
  unfold mutantBudget; omega

/-- Below the one-week cap, the per-mutant budget always covers both command deadlines plus drift hashing. -/
theorem mutantBudget_covers_commands_and_drift (buildMs testMs totalBytes : Nat)
    (hcap : buildMs + testMs + 15000 + totalBytes / 1024 ≤ 604800000) :
    buildMs + testMs + totalBytes / 1024 ≤ mutantBudget buildMs testMs totalBytes := by
  unfold mutantBudget; omega

/-- More discovered source bytes never shrink the per-mutant fiber budget. -/
theorem mutantBudget_mono_bytes (buildMs testMs b1 b2 : Nat) (h : b1 ≤ b2) :
    mutantBudget buildMs testMs b1 ≤ mutantBudget buildMs testMs b2 := by
  have hd : b1 / 1024 ≤ b2 / 1024 := Nat.div_le_div_right h
  unfold mutantBudget; omega

/-! ## File times in the worker copy [EXEC-WORKSPACE] -/

/-- `nextFileSecond` in `workspace.ospml`: every mutant write and restore advances the file's modification time
strictly past both its previous second and the current wall-clock second, so time-and-size caches never see
two writes in the same second. -/
def nextFileSecond (prev now : Nat) : Nat := max prev now + 1

/-- A write never shares a second with the file's previous modification time. -/
theorem nextFileSecond_gt_prev (prev now : Nat) : prev < nextFileSecond prev now := by
  unfold nextFileSecond; omega

/-- A write is strictly later than the current wall-clock second (and any artifact built at `now`). -/
theorem nextFileSecond_gt_now (prev now : Nat) : now < nextFileSecond prev now := by
  unfold nextFileSecond; omega

/-- A mutant write followed by its restore produces three strictly increasing seconds: never the same second twice. -/
theorem mutant_then_restore_strictly_later (base nowMut nowRest : Nat) :
    let afterMut := nextFileSecond base nowMut
    let afterRest := nextFileSecond afterMut nowRest
    base < afterMut ∧ afterMut < afterRest ∧ base < afterRest := by
  simp only [nextFileSecond]; omega

/-! ## Splice and workspace drift [MODEL-MUTANT] [EXEC-WORKSPACE] [PROOF-ENGINE] -/

/-- `applyMutant` in `splice.ospml` over byte lists: succeeds only when the span fits and holds `orig`. -/
def spliceBytes {α : Type} [DecidableEq α] (src : List α) (start stop : Nat) (orig repl : List α) :
    Option (List α) :=
  if start ≤ stop ∧ stop ≤ src.length ∧ (src.drop start).take (stop - start) = orig then
    some (src.take start ++ repl ++ src.drop stop)
  else
    none

private theorem take_append_drop_span {α : Type} (src : List α) (start stop : Nat)
    (h1 : start ≤ stop) :
    src.take start ++ (src.drop start).take (stop - start) ++ src.drop stop = src := by
  have hdrop : (src.drop start).take (stop - start) ++ (src.drop start).drop (stop - start) = src.drop start :=
    List.take_append_drop (stop - start) (src.drop start)
  have hdd : (src.drop start).drop (stop - start) = src.drop stop := by
    rw [List.drop_drop]
    congr 1
    omega
  rw [hdd] at hdrop
  rw [List.append_assoc, hdrop, List.take_append_drop]

/-- Applying a mutant replaces the span's bytes with `repl` and leaves every byte outside the span untouched. -/
theorem splice_preserves_outside_and_replaces_span {α : Type} [DecidableEq α]
    (src orig repl out : List α) (start stop : Nat)
    (h : spliceBytes src start stop orig repl = some out) :
    out.take start = src.take start ∧
    (out.drop start).take repl.length = repl ∧
    out.drop (start + repl.length) = src.drop stop := by
  unfold spliceBytes at h
  split at h
  · rename_i hcond
    rcases hcond with ⟨h1, h2, _⟩
    cases h
    have hlen : (src.take start).length = start := List.length_take_of_le (by omega)
    refine ⟨?_, ?_, ?_⟩
    · rw [List.append_assoc, List.take_left' hlen]
    · rw [List.append_assoc, List.drop_left' hlen, List.take_left]
    · have hlen2 : (src.take start ++ repl).length = start + repl.length := by
        rw [List.length_append, hlen]
      rw [List.drop_left' hlen2]
  · cases h

/-- Reversing the splice with `orig` restores the exact original byte sequence byte for byte [EXEC-WORKSPACE]. -/
theorem splice_roundtrip_restores_original {α : Type} [DecidableEq α]
    (src orig repl out : List α) (start stop : Nat)
    (h : spliceBytes src start stop orig repl = some out) :
    spliceBytes out start (start + repl.length) repl orig = some src := by
  have hparts := splice_preserves_outside_and_replaces_span src orig repl out start stop h
  unfold spliceBytes at h
  split at h
  · rename_i hcond
    rcases hcond with ⟨h1, h2, horig⟩
    have hout : out = src.take start ++ repl ++ src.drop stop := by cases h; rfl
    have hlen_take : (src.take start).length = start := List.length_take_of_le (by omega)
    have hlen_out : start + repl.length ≤ out.length := by
      rw [hout, List.length_append, List.length_append, hlen_take]
      omega
    have hspan : (out.drop start).take (start + repl.length - start) = repl := by
      have hsub : start + repl.length - start = repl.length := by omega
      rw [hsub]
      exact hparts.2.1
    unfold spliceBytes
    rw [if_pos ⟨by omega, hlen_out, hspan⟩]
    congr 1
    rw [hparts.1, hparts.2.2, ← horig]
    exact take_append_drop_span src start stop h1
  · cases h

/-- `workspaceDrift` in `workspace.ospml`: a copy is clean iff every discovered source file keeps its
discovery hash [EXEC-WORKSPACE] [SCORE-HONEST]. -/
def copyClean (discovered : List (String × String)) (actual : String → Option String) : Bool :=
  discovered.all (fun p => actual p.1 == some p.2)

/-- Any discovered source file whose bytes changed or vanished makes the copy dirty (stops the run). -/
theorem drifted_source_never_clean (discovered : List (String × String)) (actual : String → Option String)
    (path hash : String) (hmem : (path, hash) ∈ discovered) (hdiff : actual path ≠ some hash) :
    copyClean discovered actual = false := by
  unfold copyClean
  cases h : discovered.all (fun p => actual p.1 == some p.2)
  · rfl
  · have hall := List.all_eq_true.mp h (path, hash) hmem
    have heq : actual path = some hash := beq_iff_eq.mp hall
    exact absurd heq hdiff

/-- `poolDrift` in `alone.ospml`: every active worker copy in a side-by-side baseline must stay clean
[EXEC-WORKSPACE] [EXEC-LOAD]. -/
def poolClean (discovered : List (String × String)) (copies : List (String → Option String)) : Bool :=
  copies.all (fun actual => copyClean discovered actual)

/-- Any unmutated baseline (first baseline, side-by-side pool probe, or alone re-baseline) may continue only when
every active worker copy stayed clean; drift in any copy stops the run [EXEC-WORKSPACE] [SCORE-HONEST]. -/
def unmutatedRunMayContinue (green : Bool) (discovered : List (String × String))
    (copies : List (String → Option String)) : Bool :=
  poolClean discovered copies && green

/-- Drift in any single worker copy of a side-by-side baseline makes the pool dirty. -/
theorem drifted_worker_in_pool_never_clean (discovered : List (String × String))
    (copies : List (String → Option String)) (actual : String → Option String)
    (path hash : String) (hw : actual ∈ copies) (hmem : (path, hash) ∈ discovered)
    (hdiff : actual path ≠ some hash) :
    poolClean discovered copies = false := by
  have hdirty := drifted_source_never_clean discovered actual path hash hmem hdiff
  unfold poolClean
  cases h : copies.all (fun a => copyClean discovered a)
  · rfl
  · have hall := List.all_eq_true.mp h actual hw
    rw [hdirty] at hall
    cases hall

/-- Drift during any unmutated baseline stops the run whether the command exited green or red [EXEC-WORKSPACE]. -/
theorem drifted_unmutated_run_stops (green : Bool) (discovered : List (String × String))
    (copies : List (String → Option String)) (actual : String → Option String)
    (path hash : String) (hw : actual ∈ copies) (hmem : (path, hash) ∈ discovered)
    (hdiff : actual path ≠ some hash) :
    unmutatedRunMayContinue green discovered copies = false := by
  have hp := drifted_worker_in_pool_never_clean discovered copies actual path hash hw hmem hdiff
  simp [unmutatedRunMayContinue, hp]

/-! ## File scope and non-empty selection [SCOPE-FILES] [SAFETY-INPUT] -/

/-- `plainMatches` in `scope.ospml` over `/`-separated path segments: exact match or strict directory prefix. -/
def segPrefix : List String → List String → Bool
  | [], _ => true
  | p :: ps, s :: ss => p == s && segPrefix ps ss
  | _ :: _, [] => false

/-- `inScope` in `scope.ospml`: empty sources allow every path; non-empty sources require a match;
any matching exclude always drops the path. -/
def inScope (matchesPat : String → String → Bool) (sources excludes : List String) (path : String) : Bool :=
  let srcOk := match sources with
    | [] => true
    | _ => sources.any (fun p => matchesPat p path)
  srcOk && !(excludes.any (fun p => matchesPat p path))

/-- Excludes always win over sources, even when the exact same pattern is in `--source` [SCOPE-FILES]. -/
theorem exclude_wins_over_source (matchesPat : String → String → Bool)
    (sources excludes : List String) (path pat : String)
    (hmem : pat ∈ excludes) (hmatch : matchesPat pat path = true) :
    inScope matchesPat sources excludes path = false := by
  have hany : excludes.any (fun p => matchesPat p path) = true :=
    List.any_eq_true.mpr ⟨pat, hmem, hmatch⟩
  simp [inScope, hany]

/-- When `--source` is omitted, any path matching no exclude is in scope. -/
theorem empty_sources_allows_unexcluded (matchesPat : String → String → Bool)
    (excludes : List String) (path : String)
    (hno : excludes.any (fun p => matchesPat p path) = false) :
    inScope matchesPat [] excludes path = true := by
  simp [inScope, hno]

/-- When `--source` is non-empty, an in-scope path must match at least one source entry. -/
theorem nonempty_sources_requires_match (matchesPat : String → String → Bool)
    (s : String) (ss excludes : List String) (path : String)
    (hin : inScope matchesPat (s :: ss) excludes path = true) :
    ∃ p ∈ s :: ss, matchesPat p path = true := by
  simp only [inScope, Bool.and_eq_true] at hin
  exact List.any_eq_true.mp hin.1

/-- A plain directory prefix never matches a sibling whose first segment differs (`lib` never matches `lib2/a`). -/
theorem plain_prefix_never_matches_sibling (p s : String) (ps ss : List String) (hne : p ≠ s) :
    segPrefix (p :: ps) (s :: ss) = false := by
  have hbeq : (p == s) = false := beq_false_of_ne hne
  simp [segPrefix, hbeq]

/-- Selecting zero files is always refused, never an empty green discovery [SCOPE-FILES]. -/
def requireNonEmpty {α : Type} (files : List α) : Option (List α) :=
  match files with
  | [] => none
  | _ :: _ => some files

theorem empty_selection_always_refused {α : Type} :
    requireNonEmpty ([] : List α) = none := rfl

theorem nonempty_selection_accepted {α : Type} (x : α) (xs : List α) :
    requireNonEmpty (x :: xs) = some (x :: xs) := rfl

/-! ## Bounded baseline output tail [EXEC-PIPELINE] [SAFETY-INPUT] -/

/-- Tail window into a capture file of `size` bytes, bounded by `maxBytes` (`readTailLines` in `baseline_output.ospml`). -/
def tailStart (size maxBytes : Nat) : Nat := size - maxBytes

def tailLen (size maxBytes : Nat) : Nat := size - tailStart size maxBytes

/-- The tail window never reads more than `maxBytes` bytes, regardless of file size. -/
theorem tailLen_le_maxBytes (size maxBytes : Nat) : tailLen size maxBytes ≤ maxBytes := by
  unfold tailLen tailStart; omega

/-- The tail window always ends at the exact end of the file (`start + len = size`). -/
theorem tailStart_add_len (size maxBytes : Nat) : tailStart size maxBytes + tailLen size maxBytes = size := by
  unfold tailLen tailStart; omega

/-- `lastLines` in `baseline_output.ospml`: keep at most `limit` trailing lines. -/
def lastLines {α : Type} (lines : List α) (limit : Nat) : List α :=
  if lines.length > limit then lines.drop (lines.length - limit) else lines

/-- `lastLines` never returns more than `limit` lines and never grows the input. -/
theorem lastLines_bounded {α : Type} (lines : List α) (limit : Nat) :
    (lastLines lines limit).length ≤ limit ∧ (lastLines lines limit).length ≤ lines.length := by
  unfold lastLines
  split
  · rw [List.length_drop]; omega
  · omega

/-- Whether `safeByte` passes byte `b` through raw (printable ASCII excluding backslash). -/
def isRawSafeByte (b : Nat) : Bool := b != 92 && b ≥ 32 && b < 127

/-- No C0 control byte, DEL, backslash or non-ASCII byte ever passes through raw [SAFETY-INPUT]. -/
theorem unsafe_byte_never_raw (b : Nat) (h : b < 32 ∨ b = 92 ∨ b ≥ 127) : isRawSafeByte b = false := by
  rcases h with h | h | h <;> simp [isRawSafeByte] <;> omega

/-! ## Bounded single-line terminal snippets [REPORT-TERMINAL] [SAFETY-INPUT] -/

/-- One token in `snippetFrom` (`report_terminal.ospml`): either a line break (`\n`/`\r`) or an escaped token of
`width` bytes. -/
inductive SnippetTok where
  | newline
  | text (width : Nat)
  deriving DecidableEq, Repr

/-- Output byte length and truncation flag of `snippetFrom` starting from accumulated length `acc`. -/
def snippetRun (limit : Nat) : List SnippetTok → Nat → Nat × Bool
  | [], acc => (acc, false)
  | .newline :: _, acc => (acc + 3, true)
  | .text w :: rest, acc =>
    if acc + w > limit then (acc + 3, true) else snippetRun limit rest (acc + w)

private theorem snippetRun_le (limit : Nat) (toks : List SnippetTok) (acc : Nat) (hacc : acc ≤ limit) :
    (snippetRun limit toks acc).1 ≤ limit + 3 := by
  induction toks generalizing acc with
  | nil => simp [snippetRun]; omega
  | cons t ts ih =>
    cases t with
    | newline => simp [snippetRun]; omega
    | text w =>
      unfold snippetRun
      split
      · simp; omega
      · exact ih (acc + w) (by omega)

/-- Every terminal snippet fits within `limit + 3` bytes (the limit plus `"..."`), regardless of input length. -/
theorem snippet_always_bounded (limit : Nat) (toks : List SnippetTok) :
    (snippetRun limit toks 0).1 ≤ limit + 3 :=
  snippetRun_le limit toks 0 (Nat.zero_le limit)

/-- Any multi-line input stops at the first line break and marks truncation with `"..."` [REPORT-TERMINAL]. -/
theorem snippet_newline_truncates (limit : Nat) (rest : List SnippetTok) (acc : Nat) :
    snippetRun limit (.newline :: rest) acc = (acc + 3, true) := rfl

/-! ## Symlink-safe run-folder I/O [SAFETY-SOURCE-UNTOUCHED] [SAFETY-INPUT] -/

/-- Filesystem entry kind at `<canonical dir>/<name>` as observed by `fileMode` (`lstat`), `fileSize` (`stat`),
and `canonical` (`realpath`) (`run_folder.ospml`). -/
inductive RunFolderEntry where
  | absent
  | regular
  | liveSymlink
  | danglingSymlink
  | other
  deriving DecidableEq, Repr

/-- `plainExistingInFolder` in `run_folder.ospml`: readable/overwritable iff regular file at its own canonical path. -/
def isPlainExisting : RunFolderEntry → Bool
  | .regular => true
  | _ => false

/-- `plainWritableInFolder` in `run_folder.ospml`: `fileMode` (`lstat`) absent allows creation; any existing entry
must satisfy `isPlainExisting`. -/
def isPlainWritable : RunFolderEntry → Bool
  | .absent => true
  | e => isPlainExisting e

/-- No live symlink, dangling symlink or non-regular entry is ever writable in a run folder [SAFETY-SOURCE-UNTOUCHED]. -/
theorem link_never_writable_in_run_folder (e : RunFolderEntry)
    (h : e = .liveSymlink ∨ e = .danglingSymlink ∨ e = .other) :
    isPlainWritable e = false := by
  rcases h with rfl | rfl | rfl <;> rfl

/-- Only an absent path or an existing plain regular file may be written in a run folder [SAFETY-SOURCE-UNTOUCHED]. -/
theorem only_absent_or_regular_writable (e : RunFolderEntry) :
    isPlainWritable e = true ↔ e = .absent ∨ e = .regular := by
  cases e <;> simp [isPlainWritable, isPlainExisting]

/-- Only an existing plain regular file may be read from a run folder [SAFETY-INPUT]. -/
theorem only_regular_readable (e : RunFolderEntry) :
    isPlainExisting e = true ↔ e = .regular := by
  cases e <;> simp [isPlainExisting]

/-! ## Exclusive workspace folder creation [SAFETY-SOURCE-UNTOUCHED] [SAFETY-INPUT] -/

/-- Filesystem entry kind at a candidate workspace path (`scratch` or `worker-N`) as observed by `lstat`/`mkdir`
(`workspace.ospml`). -/
inductive WorkspaceEntry where
  | absent
  | dir
  | regular
  | symlinkToDir
  | symlinkToFile
  | danglingSymlink
  | fifoOrSpecial
  deriving DecidableEq, Repr

/-- `plainScratchDir` in `workspace.ospml`: `scratch` may host worker folders only when absent (created fresh) or
already a real directory at its own canonical path, never a symlink or non-directory. -/
def scratchAllowed : WorkspaceEntry → Bool
  | .absent | .dir => true
  | _ => false

/-- `exclusiveWorkspaceDir` in `workspace.ospml`: `makeDirExclusive` creates `worker-N` only when nothing exists
at that path; any pre-existing directory, symlink, file or FIFO is refused. -/
def workspaceCreatable : WorkspaceEntry → Bool
  | .absent => true
  | _ => false

/-- `makeWorkspace` proceeds only when `scratch` is plain and `worker-N` is absent (`makeDirExclusive`). -/
def makeWorkspaceAllowed (scratch target : WorkspaceEntry) : Bool :=
  scratchAllowed scratch && workspaceCreatable target

/-- No existing directory, symlink, file or FIFO is ever followed, opened or overwritten by `makeWorkspace`
[SAFETY-SOURCE-UNTOUCHED] [SAFETY-INPUT]. -/
theorem workspace_never_follows_or_reuses_existing (scratch target : WorkspaceEntry) (hne : target ≠ .absent) :
    makeWorkspaceAllowed scratch target = false := by
  cases target <;> simp [makeWorkspaceAllowed, workspaceCreatable] at hne ⊢

/-- A symlinked or non-directory `scratch` folder is never accepted by `makeWorkspace` [SAFETY-SOURCE-UNTOUCHED]. -/
theorem symlinked_scratch_never_accepted (scratch target : WorkspaceEntry)
    (h : scratch ≠ .absent ∧ scratch ≠ .dir) :
    makeWorkspaceAllowed scratch target = false := by
  cases scratch <;> simp [makeWorkspaceAllowed, scratchAllowed] at h ⊢

/-- `makeWorkspace` succeeds if and only if `scratch` is absent or a real directory and `worker-N` is absent. -/
theorem makeWorkspace_iff_plain_scratch_and_absent_target (scratch target : WorkspaceEntry) :
    makeWorkspaceAllowed scratch target = true ↔ (scratch = .absent ∨ scratch = .dir) ∧ target = .absent := by
  cases scratch <;> cases target <;> simp [makeWorkspaceAllowed, scratchAllowed, workspaceCreatable]

/-- `cleanWorkspaces` in `workers.ospml`: only worker indices `< prior` previously created by the engine are
cleaned before rebuilding; any later worker (`idx ≥ prior`) is never removed and must pass `makeWorkspace` fresh. -/
def workerCleanedBeforeCreate (prior idx : Nat) : Bool := decide (idx < prior)

theorem new_worker_never_cleaned_before_create (prior idx : Nat) (h : prior ≤ idx) :
    workerCleanedBeforeCreate prior idx = false := by
  simp [workerCleanedBeforeCreate]; omega

/-! ## Post-creation verified workspace & directory guard [SAFETY-SOURCE-UNTOUCHED] [SAFETY-INPUT] -/

/-- `isPlainVerifiedDir` in `run_folder.ospml` / `verifyWorkspaceRoot` in `workspace.ospml`: once created
exclusively at canonical path `expected`, a workspace, scratch or run folder is trusted only when `expected` is
non-empty, `canonical expected = some expected` (neither the folder nor any ancestor was swapped for a link), and
`listDir` confirms it is still a real directory (not a FIFO, regular file, absent or dangling link). -/
def isPlainVerifiedDir (expected : String) (canon : Option String) (entry : WorkspaceEntry) : Bool :=
  expected != "" && canon == some expected && entry == .dir

/-- `plainWorkspacePath` in `workspace.ospml` / `plainExistingAtReal` in `run_folder.ospml`: any read, write,
`chmod`, `touch` or drift check requires both `isPlainVerifiedDir` on the workspace root AND `isPlainExisting` on
the relative file inside it. -/
def plainWorkspacePathAllowed (expectedRoot : String) (canonRoot : Option String)
    (rootEntry : WorkspaceEntry) (fileEntry : RunFolderEntry) : Bool :=
  isPlainVerifiedDir expectedRoot canonRoot rootEntry && isPlainExisting fileEntry

/-- Swapping a workspace root (or an ancestor) for a symlink to the project, a subfolder, an outside folder, a
dangling link, a FIFO, a regular file or deleting it is always refused before any write, `chmod`, `touch` or
drift check [SAFETY-SOURCE-UNTOUCHED] [SAFETY-INPUT]. -/
theorem swapped_workspace_root_refused (expectedRoot : String) (canonRoot : Option String)
    (rootEntry : WorkspaceEntry) (fileEntry : RunFolderEntry)
    (hbad : canonRoot ≠ some expectedRoot ∨ rootEntry ≠ .dir) :
    isPlainVerifiedDir expectedRoot canonRoot rootEntry = false ∧
      plainWorkspacePathAllowed expectedRoot canonRoot rootEntry fileEntry = false := by
  rcases hbad with hcanon | hentry
  · have hc : (canonRoot == some expectedRoot) = false := beq_false_of_ne hcanon
    simp [isPlainVerifiedDir, plainWorkspacePathAllowed, hc]
  · have he : (rootEntry == WorkspaceEntry.dir) = false := beq_false_of_ne hentry
    simp [isPlainVerifiedDir, plainWorkspacePathAllowed, he]

/-- `plainWorkspacePath` succeeds if and only if the workspace root is non-empty, stays at its exact canonical
path as a real directory, and the target inside it is a plain regular file. -/
theorem plainWorkspacePath_iff_verified_dir_and_regular_file (expectedRoot : String) (canonRoot : Option String)
    (rootEntry : WorkspaceEntry) (fileEntry : RunFolderEntry) :
    plainWorkspacePathAllowed expectedRoot canonRoot rootEntry fileEntry = true ↔
      expectedRoot ≠ "" ∧ canonRoot = some expectedRoot ∧ rootEntry = .dir ∧ fileEntry = .regular := by
  cases fileEntry <;> simp [plainWorkspacePathAllowed, isPlainVerifiedDir, isPlainExisting, and_assoc]

/-- `checkedWorkspace` + `runUnderArgs` in `runner_command.ospml`: every build and test stage verifies the
workspace root before starting (`preOk`) and immediately after returning (`postOk`); any swap turns the stage
end into `died`, never allowing a kill or survival [SAFETY-SOURCE-UNTOUCHED] [SCORE-HONEST]. -/
def checkedStageEnd (preOk postOk : Bool) (raw : CommandEnd) : CommandEnd :=
  if preOk && postOk then raw else .died

theorem stage_after_workspace_swap_is_never_kill (preOk postOk : Bool) (raw : CommandEnd)
    (hswap : preOk = false ∨ postOk = false) :
    checkedStageEnd preOk postOk raw = .died ∧
      judgeTest (checkedStageEnd preOk postOk raw) = .runtimeError ∧
      judgeTest (checkedStageEnd preOk postOk raw) ≠ .killed ∧
      judgeBuildStopped (checkedStageEnd preOk postOk raw) = .runtimeError := by
  rcases hswap with rfl | rfl <;> simp [checkedStageEnd, judgeTest, judgeBuildStopped, outcomeStatus]

/-- `cleanVerifiedDir` + `removePlainOrUnlink` in `run_folder.ospml`: never unlocks or removes a directory tree
when the parent was swapped or the target itself is a symlink [SAFETY-CLEANUP] [SAFETY-SOURCE-UNTOUCHED]. -/
inductive CleanAction where
  | skip | refuseParent | unlockRemoveTree | unlinkOnly
  deriving DecidableEq, Repr

def cleanVerifiedAction (parentOk existsEntry matchesCanon : Bool) : CleanAction :=
  if !parentOk then .refuseParent
  else if !existsEntry then .skip
  else if matchesCanon then .unlockRemoveTree
  else .unlinkOnly

theorem cleanVerifiedDir_never_removes_tree_on_symlink_or_swapped_parent
    (parentOk existsEntry matchesCanon : Bool)
    (h : parentOk = false ∨ matchesCanon = false) :
    cleanVerifiedAction parentOk existsEntry matchesCanon ≠ .unlockRemoveTree := by
  cases parentOk <;> cases existsEntry <;> cases matchesCanon <;> simp_all [cleanVerifiedAction]

theorem cleanVerifiedDir_unlocks_iff_plain_parent_and_target
    (parentOk existsEntry matchesCanon : Bool) :
    cleanVerifiedAction parentOk existsEntry matchesCanon = .unlockRemoveTree ↔
      parentOk = true ∧ existsEntry = true ∧ matchesCanon = true := by
  cases parentOk <;> cases existsEntry <;> cases matchesCanon <;> decide

/-! ## Source-file byte validation at discovery [SAFETY-INPUT] [REPORT-ELEMENTS] -/

def isContByte (b : Nat) : Bool := 128 ≤ b && b ≤ 191

/-- `utf8Next` in `discover.ospml`: consumes one valid UTF-8 code point (returning its lead byte and remaining
bytes), or `none` on any invalid UTF-8 sequence. -/
def utf8Step : List Nat → Option (Nat × List Nat)
  | [] => none
  | b0 :: rest =>
    if b0 < 128 then some (b0, rest)
    else if 194 ≤ b0 && b0 ≤ 223 then
      match rest with
      | b1 :: tail => if isContByte b1 then some (b0, tail) else none
      | _ => none
    else if 224 ≤ b0 && b0 ≤ 239 then
      match rest with
      | b1 :: b2 :: tail =>
        if isContByte b1 && isContByte b2 && (b0 != 224 || 160 ≤ b1) && (b0 != 237 || b1 ≤ 159) then
          some (b0, tail)
        else none
      | _ => none
    else if 240 ≤ b0 && b0 ≤ 244 then
      match rest with
      | b1 :: b2 :: b3 :: tail =>
        if isContByte b1 && isContByte b2 && isContByte b3 && (b0 != 240 || 144 ≤ b1) && (b0 != 244 || b1 ≤ 143) then
          some (b0, tail)
        else none
      | _ => none
    else none

private theorem utf8Step_shorter (bs tail : List Nat) (b0 : Nat) (h : utf8Step bs = some (b0, tail)) :
    tail.length < bs.length := by
  cases bs with
  | nil => simp [utf8Step] at h
  | cons x rest =>
    simp only [utf8Step] at h
    split at h
    · cases h; simp
    · split at h
      · cases rest with
        | nil => cases h
        | cons b1 tl =>
          dsimp only at h; split at h
          · cases h; simp; omega
          · cases h
      · split at h
        · cases rest with
          | nil => cases h
          | cons b1 r1 =>
            cases r1 with
            | nil => cases h
            | cons b2 tl =>
              dsimp only at h; split at h
              · cases h; simp; omega
              · cases h
        · split at h
          · cases rest with
            | nil => cases h
            | cons b1 r1 =>
              cases r1 with
              | nil => cases h
              | cons b2 r2 =>
                cases r2 with
                | nil => cases h
                | cons b3 tl =>
                  dsimp only at h; split at h
                  · cases h; simp; omega
                  · cases h
          · cases h

private theorem utf8Step_nul_in_tail (bs tail : List Nat) (b0 : Nat)
    (hstep : utf8Step bs = some (b0, tail)) (h0 : 0 ∈ bs) :
    b0 = 0 ∨ 0 ∈ tail := by
  cases bs with
  | nil => cases h0
  | cons x rest =>
    simp only [utf8Step] at hstep
    split at hstep
    · cases hstep
      rcases List.mem_cons.mp h0 with rfl | ht
      · exact Or.inl rfl
      · exact Or.inr ht
    · split at hstep
      · cases rest with
        | nil => cases hstep
        | cons b1 tl =>
          dsimp only at hstep; split at hstep
          · rename_i hc
            cases hstep
            rcases List.mem_cons.mp h0 with rfl | h1
            · omega
            · rcases List.mem_cons.mp h1 with rfl | ht
              · simp [isContByte] at hc
              · exact Or.inr ht
          · cases hstep
      · split at hstep
        · cases rest with
          | nil => cases hstep
          | cons b1 r1 =>
            cases r1 with
            | nil => cases hstep
            | cons b2 tl =>
              dsimp only at hstep; split at hstep
              · rename_i hc
                cases hstep
                rcases List.mem_cons.mp h0 with rfl | h1
                · omega
                · rcases List.mem_cons.mp h1 with rfl | h2
                  · simp [isContByte] at hc
                  · rcases List.mem_cons.mp h2 with rfl | ht
                    · simp [isContByte] at hc
                    · exact Or.inr ht
              · cases hstep
        · split at hstep
          · cases rest with
            | nil => cases hstep
            | cons b1 r1 =>
              cases r1 with
              | nil => cases hstep
              | cons b2 r2 =>
                cases r2 with
                | nil => cases hstep
                | cons b3 tl =>
                  dsimp only at hstep; split at hstep
                  · rename_i hc
                    cases hstep
                    rcases List.mem_cons.mp h0 with rfl | h1
                    · omega
                    · rcases List.mem_cons.mp h1 with rfl | h2
                      · simp [isContByte] at hc
                      · rcases List.mem_cons.mp h2 with rfl | h3
                        · simp [isContByte] at hc
                        · rcases List.mem_cons.mp h3 with rfl | ht
                          · simp [isContByte] at hc
                          · exact Or.inr ht
                  · cases hstep
          · cases hstep

/-- `scanSourceBytes` in `discover.ospml`: `0` = valid UTF-8 without NUL, `-1` = invalid UTF-8, `-2` = valid UTF-8
containing a NUL byte (`readFile` cannot splice NUL-containing files). -/
def scanSourceBytes (bs : List Nat) (sawNul : Bool) : Int :=
  match bs with
  | [] => if sawNul then -2 else 0
  | b :: rest =>
    match h : utf8Step (b :: rest) with
    | none => -1
    | some (b0, tail) =>
      have : tail.length < (b :: rest).length := utf8Step_shorter (b :: rest) tail b0 h
      scanSourceBytes tail (sawNul || b0 == 0)
termination_by bs.length

private theorem scanSourceBytes_sawNul_never_zero (bs : List Nat) :
    scanSourceBytes bs true ≠ 0 := by
  unfold scanSourceBytes
  split
  · decide
  · rename_i b rest
    split
    · decide
    · rename_i b0 tail h
      have : tail.length < (b :: rest).length := utf8Step_shorter (b :: rest) tail b0 h
      simpa using scanSourceBytes_sawNul_never_zero tail
termination_by bs.length

/-- No file containing a NUL byte (`0x00`) is ever accepted as valid source bytes at discovery [SAFETY-INPUT]. -/
theorem nul_byte_never_accepted (bs : List Nat) (sawNul : Bool) (h0 : 0 ∈ bs) :
    scanSourceBytes bs sawNul ≠ 0 := by
  unfold scanSourceBytes
  split
  · cases h0
  · rename_i b rest
    split
    · decide
    · rename_i b0 tail h
      have : tail.length < (b :: rest).length := utf8Step_shorter (b :: rest) tail b0 h
      rcases utf8Step_nul_in_tail (b :: rest) tail b0 h h0 with rfl | htail
      · simpa using scanSourceBytes_sawNul_never_zero tail
      · exact nul_byte_never_accepted tail (sawNul || b0 == 0) htail
termination_by bs.length

/-- Every non-NUL ASCII byte sequence is accepted at discovery. -/
theorem valid_ascii_non_nul_accepted (bs : List Nat) (h : ∀ b ∈ bs, 1 ≤ b ∧ b < 128) :
    scanSourceBytes bs false = 0 := by
  induction bs with
  | nil => simp [scanSourceBytes]
  | cons b0 rest ih =>
    have hb0 := h b0 (List.mem_cons_self ..)
    have hstep : utf8Step (b0 :: rest) = some (b0, rest) := by
      simp [utf8Step, hb0.2]
    have hne : (b0 == 0) = false := beq_false_of_ne (by omega)
    unfold scanSourceBytes
    dsimp only
    split
    · rename_i hnone; rw [hstep] at hnone; cases hnone
    · rename_i b1 tl hsome
      rw [hstep] at hsome; cases hsome
      simp only [Bool.false_or, hne]
      exact ih (fun b hb => h b (List.mem_cons_of_mem b0 hb))

/-! ## HTML and terminal escaping and mutant-line placement [REPORT-FORMATS] [REPORT-TERMINAL] [SAFETY-INPUT] [MODEL-SKIP] -/

/-- Hex digit ASCII byte (`'0'..'9'`, `'a'..'f'`) for `n < 16`, mirroring `hexDigit` in `report_terminal.ospml`. -/
def hexDigitByte (n : Nat) : Nat :=
  if n < 10 then 48 + n else 87 + n

/-- Safe ASCII byte for HTML text/attribute content: never `<`, `>`, `"`, `'`, DEL, or a raw C0 control
other than horizontal tab (`\t`) and line feed (`\n`) [SAFETY-INPUT]. -/
def isHtmlSafeByte (b : Nat) : Prop :=
  b ≠ 60 ∧ b ≠ 62 ∧ b ≠ 34 ∧ b ≠ 39 ∧ (b ≥ 32 ∨ b = 9 ∨ b = 10) ∧ b ≠ 127

/-- Safe byte for terminal output: never a C0 control byte (`< 32`) or DEL (`127`) [SAFETY-INPUT]. -/
def isTerminalSafeByte (b : Nat) : Prop :=
  b ≥ 32 ∧ b ≠ 127

/-- `\xHH` escape for an invalid or control byte, mirroring `"\\x${hexByte b}"` in `report_terminal.ospml`. -/
def escapeHexByte (b : Nat) : List Nat :=
  [92, 120, hexDigitByte (b / 16), hexDigitByte (b % 16)]

/-- `c1Escape` in `report_terminal.ospml` for the second byte of a C1 control (`U+0080..U+009F`). -/
def escapeC1Bytes (next : Nat) : List Nat :=
  [92, 117, 48, 48, hexDigitByte (next / 16), hexDigitByte (next % 16)]

/-- `validUtf8Width` + `substring` in `report_terminal.ospml` for a byte `>= 128`: returns `(seq, tail)` only
for a fully valid 2-, 3-, or 4-byte UTF-8 sequence (continuation bytes `0x80..0xBF`, no overlongs, no surrogates,
max `U+10FFFF`); returns `none` otherwise [SAFETY-INPUT]. -/
def validUtf8Multi : List Nat → Option (List Nat × List Nat)
  | b0 :: rest =>
    if 194 ≤ b0 && b0 ≤ 223 then
      match rest with
      | b1 :: tail => if isContByte b1 then some ([b0, b1], tail) else none
      | _ => none
    else if 224 ≤ b0 && b0 ≤ 239 then
      match rest with
      | b1 :: b2 :: tail =>
        if isContByte b1 && isContByte b2 && (b0 != 224 || 160 ≤ b1) && (b0 != 237 || b1 ≤ 159) then
          some ([b0, b1, b2], tail)
        else none
      | _ => none
    else if 240 ≤ b0 && b0 ≤ 244 then
      match rest with
      | b1 :: b2 :: b3 :: tail =>
        if isContByte b1 && isContByte b2 && isContByte b3 && (b0 != 240 || 144 ≤ b1) && (b0 != 244 || b1 ≤ 143) then
          some ([b0, b1, b2, b3], tail)
        else none
      | _ => none
    else none
  | [] => none

private theorem validUtf8Multi_shorter (bs seq tail : List Nat)
    (h : validUtf8Multi bs = some (seq, tail)) : tail.length < bs.length := by
  cases bs with
  | nil => simp [validUtf8Multi] at h
  | cons b0 rest =>
    simp only [validUtf8Multi] at h
    split at h
    · cases rest with
      | nil => cases h
      | cons b1 tl =>
        dsimp only at h; split at h
        · cases h; simp; omega
        · cases h
    · split at h
      · cases rest with
        | nil => cases h
        | cons b1 r1 =>
          cases r1 with
          | nil => cases h
          | cons b2 tl =>
            dsimp only at h; split at h
            · cases h; simp; omega
            · cases h
      · split at h
        · cases rest with
          | nil => cases h
          | cons b1 r1 =>
            cases r1 with
            | nil => cases h
            | cons b2 r2 =>
              cases r2 with
              | nil => cases h
              | cons b3 tl =>
                dsimp only at h; split at h
                · cases h; simp; omega
                · cases h
        · cases h

private theorem validUtf8Multi_bytes_ge_128 (bs seq tail : List Nat)
    (h : validUtf8Multi bs = some (seq, tail)) : ∀ c ∈ seq, 128 ≤ c := by
  cases bs with
  | nil => simp [validUtf8Multi] at h
  | cons b0 rest =>
    simp only [validUtf8Multi] at h
    split at h
    · rename_i h2
      cases rest with
      | nil => cases h
      | cons b1 tl =>
        dsimp only at h; split at h
        · rename_i hc; cases h
          intro c hc2
          simp only [List.mem_cons, List.not_mem_nil, or_false] at hc2
          simp only [Bool.and_eq_true, decide_eq_true_eq, isContByte] at h2 hc
          rcases hc2 with rfl | rfl <;> omega
        · cases h
    · split at h
      · rename_i h3
        cases rest with
        | nil => cases h
        | cons b1 r1 =>
          cases r1 with
          | nil => cases h
          | cons b2 tl =>
            dsimp only at h; split at h
            · rename_i hc; cases h
              intro c hc3
              simp only [List.mem_cons, List.not_mem_nil, or_false] at hc3
              simp only [Bool.and_eq_true, decide_eq_true_eq, isContByte] at h3 hc
              rcases hc3 with rfl | rfl | rfl <;> omega
            · cases h
      · split at h
        · rename_i h4
          cases rest with
          | nil => cases h
          | cons b1 r1 =>
            cases r1 with
            | nil => cases h
            | cons b2 r2 =>
              cases r2 with
              | nil => cases h
              | cons b3 tl =>
                dsimp only at h; split at h
                · rename_i hc; cases h
                  intro c hc4
                  simp only [List.mem_cons, List.not_mem_nil, or_false] at hc4
                  simp only [Bool.and_eq_true, decide_eq_true_eq, isContByte] at h4 hc
                  rcases hc4 with rfl | rfl | rfl | rfl <;> omega
                · cases h
        · cases h

private theorem validUtf8Multi_tail_mem (bs seq tail : List Nat)
    (h : validUtf8Multi bs = some (seq, tail)) : ∀ x ∈ tail, x ∈ bs := by
  cases bs with
  | nil => simp [validUtf8Multi] at h
  | cons b0 rest =>
    simp only [validUtf8Multi] at h
    split at h
    · cases rest with
      | nil => cases h
      | cons b1 tl =>
        dsimp only at h; split at h
        · cases h; intro x hx; simp [hx]
        · cases h
    · split at h
      · cases rest with
        | nil => cases h
        | cons b1 r1 =>
          cases r1 with
          | nil => cases h
          | cons b2 tl =>
            dsimp only at h; split at h
            · cases h; intro x hx; simp [hx]
            · cases h
      · split at h
        · cases rest with
          | nil => cases h
          | cons b1 r1 =>
            cases r1 with
            | nil => cases h
            | cons b2 r2 =>
              cases r2 with
              | nil => cases h
              | cons b3 tl =>
                dsimp only at h; split at h
                · cases h; intro x hx; simp [hx]
                · cases h
        · cases h

/-- `escapeAllWith` + `escapedStepWith` in `report_terminal.ospml`: models the exact step widths (2 for C1
controls, 1 for ASCII, 2/3/4 for fully valid multi-byte UTF-8, and 1 with `\xHH` for any invalid byte `>= 0x80`)
[SAFETY-INPUT]. -/
def escapeAllWithBytes (onAscii : Nat → List Nat) : List Nat → List Nat
  | [] => []
  | b :: rest =>
    match rest with
    | b1 :: tl =>
      if b = 194 ∧ 128 ≤ b1 ∧ b1 < 160 then
        escapeC1Bytes b1 ++ escapeAllWithBytes onAscii tl
      else if b < 128 then
        onAscii b ++ escapeAllWithBytes onAscii (b1 :: tl)
      else
        match h : validUtf8Multi (b :: b1 :: tl) with
        | some (seq, tail) =>
          have : tail.length < (b :: b1 :: tl).length := validUtf8Multi_shorter _ _ _ h
          seq ++ escapeAllWithBytes onAscii tail
        | none =>
          escapeHexByte b ++ escapeAllWithBytes onAscii (b1 :: tl)
    | [] =>
      if b < 128 then onAscii b else escapeHexByte b
termination_by bs => bs.length

/-- `isPlainHtmlByte` + `escapeHtmlSpecial` in `report_html.ospml` for any ASCII byte `b < 128`. -/
def escapeHtmlByte (b : Nat) : List Nat :=
  if b = 38 then [38, 97, 109, 112, 59]           -- `&amp;`
  else if b = 60 then [38, 108, 116, 59]          -- `&lt;`
  else if b = 62 then [38, 103, 116, 59]          -- `&gt;`
  else if b = 34 then [38, 113, 117, 111, 116, 59] -- `&quot;`
  else if b = 39 then [38, 35, 51, 57, 59]        -- `&#39;`
  else if b = 9 || b = 10 then [b]
  else if b < 32 || b = 127 then escapeHexByte b
  else [b]

/-- `escapeByte` in `report_terminal.ospml` for any ASCII byte `b < 128`. -/
def escapeTerminalByte (b : Nat) : List Nat :=
  if b = 92 then [92, 92]
  else if b < 32 || b = 127 then escapeHexByte b
  else [b]

/-- `escapeHtml` in `report_html.ospml` with real UTF-8 step widths [SAFETY-INPUT] [REPORT-HTML]. -/
def escapeHtmlBytes (bs : List Nat) : List Nat :=
  escapeAllWithBytes escapeHtmlByte bs

/-- `escapeTerminal` in `report_terminal.ospml` with real UTF-8 step widths [SAFETY-INPUT] [REPORT-TERMINAL]. -/
def escapeTerminalBytes (bs : List Nat) : List Nat :=
  escapeAllWithBytes escapeTerminalByte bs

private theorem hexDigitByte_bounds (n : Nat) (hn : n < 16) :
    (48 ≤ hexDigitByte n ∧ hexDigitByte n ≤ 57) ∨ (97 ≤ hexDigitByte n ∧ hexDigitByte n ≤ 102) := by
  unfold hexDigitByte
  split
  · left; omega
  · right; omega

private theorem hexDigitByte_htmlSafe (n : Nat) (hn : n < 16) : isHtmlSafeByte (hexDigitByte n) := by
  have hb := hexDigitByte_bounds n hn
  unfold isHtmlSafeByte; omega

private theorem hexDigitByte_termSafe (n : Nat) (hn : n < 16) : isTerminalSafeByte (hexDigitByte n) := by
  have hb := hexDigitByte_bounds n hn
  unfold isTerminalSafeByte; omega

private theorem escapeHexByte_htmlSafe (b : Nat) (hb : b < 256) :
    ∀ c ∈ escapeHexByte b, isHtmlSafeByte c := by
  intro c hc
  simp only [escapeHexByte, List.mem_cons, List.not_mem_nil, or_false] at hc
  rcases hc with rfl | rfl | rfl | rfl
  · simp [isHtmlSafeByte]
  · simp [isHtmlSafeByte]
  · exact hexDigitByte_htmlSafe (b / 16) (by omega)
  · exact hexDigitByte_htmlSafe (b % 16) (by omega)

private theorem escapeHexByte_termSafe (b : Nat) (hb : b < 256) :
    ∀ c ∈ escapeHexByte b, isTerminalSafeByte c := by
  intro c hc
  simp only [escapeHexByte, List.mem_cons, List.not_mem_nil, or_false] at hc
  rcases hc with rfl | rfl | rfl | rfl
  · simp [isTerminalSafeByte]
  · simp [isTerminalSafeByte]
  · exact hexDigitByte_termSafe (b / 16) (by omega)
  · exact hexDigitByte_termSafe (b % 16) (by omega)

private theorem escapeC1Bytes_htmlSafe (b : Nat) (hb : b < 256) :
    ∀ c ∈ escapeC1Bytes b, isHtmlSafeByte c := by
  intro c hc
  simp only [escapeC1Bytes, List.mem_cons, List.not_mem_nil, or_false] at hc
  rcases hc with rfl | rfl | rfl | rfl | rfl | rfl
  · simp [isHtmlSafeByte]
  · simp [isHtmlSafeByte]
  · simp [isHtmlSafeByte]
  · simp [isHtmlSafeByte]
  · exact hexDigitByte_htmlSafe (b / 16) (by omega)
  · exact hexDigitByte_htmlSafe (b % 16) (by omega)

private theorem escapeC1Bytes_termSafe (b : Nat) (hb : b < 256) :
    ∀ c ∈ escapeC1Bytes b, isTerminalSafeByte c := by
  intro c hc
  simp only [escapeC1Bytes, List.mem_cons, List.not_mem_nil, or_false] at hc
  rcases hc with rfl | rfl | rfl | rfl | rfl | rfl
  · simp [isTerminalSafeByte]
  · simp [isTerminalSafeByte]
  · simp [isTerminalSafeByte]
  · simp [isTerminalSafeByte]
  · exact hexDigitByte_termSafe (b / 16) (by omega)
  · exact hexDigitByte_termSafe (b % 16) (by omega)

private theorem escapeHtmlByte_safe (b : Nat) (hb : b < 128) :
    ∀ c ∈ escapeHtmlByte b, isHtmlSafeByte c := by
  unfold escapeHtmlByte
  split
  · intro c hc; simp [isHtmlSafeByte] at hc ⊢; omega
  · split
    · intro c hc; simp [isHtmlSafeByte] at hc ⊢; omega
    · split
      · intro c hc; simp [isHtmlSafeByte] at hc ⊢; omega
      · split
        · intro c hc; simp [isHtmlSafeByte] at hc ⊢; omega
        · split
          · intro c hc; simp [isHtmlSafeByte] at hc ⊢; omega
          · split
            · rename_i h910; intro c hc; simp at hc; subst hc; simp [isHtmlSafeByte] at h910 ⊢; omega
            · split
              · exact escapeHexByte_htmlSafe b (by omega)
              · rename_i h1 h2 h3 h4 h5 h6 h7
                intro c hc; simp at hc; subst hc
                simp only [Bool.or_eq_true, decide_eq_true_eq] at h6 h7
                unfold isHtmlSafeByte; omega

private theorem escapeTerminalByte_safe (b : Nat) (hb : b < 128) :
    ∀ c ∈ escapeTerminalByte b, isTerminalSafeByte c := by
  unfold escapeTerminalByte
  split
  · intro c hc; simp [isTerminalSafeByte] at hc ⊢; omega
  · split
    · exact escapeHexByte_termSafe b (by omega)
    · rename_i h1 h2
      intro c hc; simp at hc; subst hc
      simp only [Bool.or_eq_true, decide_eq_true_eq] at h2
      unfold isTerminalSafeByte; omega

private theorem escapeAllWithBytes_safe (safe : Nat → Prop) (onAscii : Nat → List Nat)
    (hascii : ∀ b < 128, ∀ c ∈ onAscii b, safe c)
    (hc1 : ∀ b < 256, ∀ c ∈ escapeC1Bytes b, safe c)
    (hhex : ∀ b < 256, ∀ c ∈ escapeHexByte b, safe c)
    (hhi : ∀ c, 128 ≤ c → safe c)
    (bs : List Nat) (hbound : ∀ b ∈ bs, b < 256) :
    ∀ c ∈ escapeAllWithBytes onAscii bs, safe c := by
  match bs with
  | [] => intro c hc; simp [escapeAllWithBytes] at hc
  | b :: rest =>
    intro c hc
    unfold escapeAllWithBytes at hc
    cases rest with
    | nil =>
      dsimp only at hc
      split at hc
      · rename_i hlt; exact hascii b hlt c hc
      · exact hhex b (hbound b (by simp)) c hc
    | cons b1 tl =>
      dsimp only at hc
      split at hc
      · rcases List.mem_append.mp hc with hhead | htail
        · exact hc1 b1 (hbound b1 (by simp)) c hhead
        · exact escapeAllWithBytes_safe safe onAscii hascii hc1 hhex hhi tl
            (fun x hx => hbound x (by simp [hx])) c htail
      · split at hc
        · rename_i hlt
          rcases List.mem_append.mp hc with hhead | htail
          · exact hascii b hlt c hhead
          · exact escapeAllWithBytes_safe safe onAscii hascii hc1 hhex hhi (b1 :: tl)
              (fun x hx => hbound x (by simp [hx])) c htail
        · split at hc
          · rename_i seq tail hvalid
            have : tail.length < (b :: b1 :: tl).length := validUtf8Multi_shorter _ _ _ hvalid
            rcases List.mem_append.mp hc with hhead | htail
            · exact hhi c (validUtf8Multi_bytes_ge_128 _ _ _ hvalid c hhead)
            · exact escapeAllWithBytes_safe safe onAscii hascii hc1 hhex hhi tail
                (fun x hx => hbound x (validUtf8Multi_tail_mem _ _ _ hvalid x hx)) c htail
          · rcases List.mem_append.mp hc with hhead | htail
            · exact hhex b (hbound b (by simp)) c hhead
            · exact escapeAllWithBytes_safe safe onAscii hascii hc1 hhex hhi (b1 :: tl)
                (fun x hx => hbound x (by simp [hx])) c htail
termination_by bs.length

/-- No untrusted byte sequence can ever emit raw `<`, `>`, `"`, `'`, DEL, or a raw C0 control (other than
`\t` and `\n`) through `escapeHtmlBytes` (modeling real multi-byte UTF-8 step widths) [SAFETY-INPUT] [REPORT-HTML]. -/
theorem html_escape_no_dangerous_byte (bs : List Nat) (hbound : ∀ b ∈ bs, b < 256) :
    ∀ c ∈ escapeHtmlBytes bs, isHtmlSafeByte c :=
  escapeAllWithBytes_safe isHtmlSafeByte escapeHtmlByte
    escapeHtmlByte_safe escapeC1Bytes_htmlSafe escapeHexByte_htmlSafe
    (fun c hc => by unfold isHtmlSafeByte; omega) bs hbound

/-- No untrusted byte sequence can ever emit a raw C0 control byte (`< 32`, including ESC/BEL/CR/LF/NUL) or DEL
(`127`) through `escapeTerminalBytes` (modeling real multi-byte UTF-8 step widths) [SAFETY-INPUT] [REPORT-TERMINAL]. -/
theorem terminal_escape_no_dangerous_byte (bs : List Nat) (hbound : ∀ b ∈ bs, b < 256) :
    ∀ c ∈ escapeTerminalBytes bs, isTerminalSafeByte c :=
  escapeAllWithBytes_safe isTerminalSafeByte escapeTerminalByte
    escapeTerminalByte_safe escapeC1Bytes_termSafe escapeHexByte_termSafe
    (fun c hc => by unfold isTerminalSafeByte; omega) bs hbound

/-- No byte `>= 0x80` followed by any ASCII byte (`< 128`, such as `<`, `>`, `"`, `'`, ESC or `\n`) can ever
swallow that ASCII byte: the invalid lead is escaped as `\xHH` and the ASCII byte is escaped on its own
[SAFETY-INPUT]. -/
theorem escape_invalid_lead_does_not_swallow_ascii (onAscii : Nat → List Nat)
    (b a : Nat) (rest : List Nat) (hb : 128 ≤ b) (ha : a < 128) :
    escapeAllWithBytes onAscii (b :: a :: rest) =
      escapeHexByte b ++ escapeAllWithBytes onAscii (a :: rest) := by
  have hnotc1 : ¬(b = 194 ∧ 128 ≤ a ∧ a < 160) := by omega
  have hnotlt : ¬(b < 128) := by omega
  have hcont : isContByte a = false := by simp [isContByte]; omega
  have hnone : validUtf8Multi (b :: a :: rest) = none := by
    simp only [validUtf8Multi]
    split
    · simp [hcont]
    · split
      · cases rest <;> simp [hcont]
      · split
        · cases rest with
          | nil => rfl
          | cons b2 r2 => cases r2 <;> simp [hcont]
        · rfl
  rw [escapeAllWithBytes]
  simp only [hnotc1, hnotlt, ↓reduceIte]
  split
  · rename_i hsome; rw [hnone] at hsome; cases hsome
  · rfl

/-- Printable ASCII outside `& < > " '` passes through `escapeHtmlByte` unchanged. -/
theorem html_escape_preserves_safe_ascii (b : Nat)
    (hlo : 32 ≤ b) (hhi : b < 127)
    (hamp : b ≠ 38) (hlt : b ≠ 60) (hgt : b ≠ 62) (hq : b ≠ 34) (hap : b ≠ 39) :
    escapeHtmlByte b = [b] := by
  unfold escapeHtmlByte
  have hnot1 : (b = 9 || b = 10) = false := by simp; omega
  have hnot2 : (b < 32 || b = 127) = false := by simp; omega
  simp [hamp, hlt, hgt, hq, hap, hnot1, hnot2]

/-- Printable ASCII outside `\` passes through `escapeTerminalByte` unchanged. -/
theorem terminal_escape_preserves_safe_ascii (b : Nat)
    (hlo : 32 ≤ b) (hhi : b < 127) (hbs : b ≠ 92) :
    escapeTerminalByte b = [b] := by
  unfold escapeTerminalByte
  have hnot : (b < 32 || b = 127) = false := by simp; omega
  simp [hbs, hnot]

private theorem scanSourceBytes_append_ascii (xs ys : List Nat)
    (hxs : ∀ b ∈ xs, 1 ≤ b ∧ b < 128) (hys : scanSourceBytes ys false = 0) :
    scanSourceBytes (xs ++ ys) false = 0 := by
  induction xs with
  | nil => simpa using hys
  | cons b0 rest ih =>
    have hb0 := hxs b0 (List.mem_cons_self ..)
    have hstep : utf8Step (b0 :: (rest ++ ys)) = some (b0, rest ++ ys) := by
      simp [utf8Step, hb0.2]
    have hne : (b0 == 0) = false := beq_false_of_ne (by omega)
    simp only [List.cons_append]
    unfold scanSourceBytes
    dsimp only
    split
    · rename_i hnone; rw [hstep] at hnone; cases hnone
    · rename_i b1 tl hsome
      rw [hstep] at hsome; cases hsome
      simp only [Bool.false_or, hne]
      exact ih (fun b hb => hxs b (List.mem_cons_of_mem b0 hb))

private theorem validUtf8Multi_append_utf8Step (bs seq tail ys : List Nat)
    (h : validUtf8Multi bs = some (seq, tail)) :
    ∃ b0, b0 ≠ 0 ∧ utf8Step (seq ++ ys) = some (b0, ys) := by
  cases bs with
  | nil => simp [validUtf8Multi] at h
  | cons b0 rest =>
    simp only [validUtf8Multi] at h
    split at h
    · rename_i h2
      cases rest with
      | nil => cases h
      | cons b1 tl =>
        dsimp only at h; split at h
        · rename_i hc; cases h
          have hge : ¬(b0 < 128) := by simp only [Bool.and_eq_true, decide_eq_true_eq] at h2; omega
          have hne0 : b0 ≠ 0 := by omega
          exact ⟨b0, hne0, by simp [utf8Step, hge, h2, hc]⟩
        · cases h
    · rename_i hn2; split at h
      · rename_i h3
        cases rest with
        | nil => cases h
        | cons b1 r1 =>
          cases r1 with
          | nil => cases h
          | cons b2 tl =>
            dsimp only at h; split at h
            · rename_i hc; cases h
              have hge : ¬(b0 < 128) := by simp only [Bool.and_eq_true, decide_eq_true_eq] at h3; omega
              have hne0 : b0 ≠ 0 := by omega
              exact ⟨b0, hne0, by simp [utf8Step, hge, hn2, h3, hc]⟩
            · cases h
      · rename_i hn3; split at h
        · rename_i h4
          cases rest with
          | nil => cases h
          | cons b1 r1 =>
            cases r1 with
            | nil => cases h
            | cons b2 r2 =>
              cases r2 with
              | nil => cases h
              | cons b3 tl =>
                dsimp only at h; split at h
                · rename_i hc; cases h
                  have hge : ¬(b0 < 128) := by simp only [Bool.and_eq_true, decide_eq_true_eq] at h4; omega
                  have hne0 : b0 ≠ 0 := by omega
                  exact ⟨b0, hne0, by simp [utf8Step, hge, hn2, hn3, h4, hc]⟩
                · cases h
        · cases h

private theorem escapeHexByte_ascii (b : Nat) (hb : b < 256) :
    ∀ c ∈ escapeHexByte b, 1 ≤ c ∧ c < 128 := by
  intro c hc
  simp only [escapeHexByte, List.mem_cons, List.not_mem_nil, or_false] at hc
  rcases hc with rfl | rfl | rfl | rfl
  · omega
  · omega
  · have := hexDigitByte_bounds (b / 16) (by omega); omega
  · have := hexDigitByte_bounds (b % 16) (by omega); omega

private theorem escapeC1Bytes_ascii (b : Nat) (hb : b < 256) :
    ∀ c ∈ escapeC1Bytes b, 1 ≤ c ∧ c < 128 := by
  intro c hc
  simp only [escapeC1Bytes, List.mem_cons, List.not_mem_nil, or_false] at hc
  rcases hc with rfl | rfl | rfl | rfl | rfl | rfl
  · omega
  · omega
  · omega
  · omega
  · have := hexDigitByte_bounds (b / 16) (by omega); omega
  · have := hexDigitByte_bounds (b % 16) (by omega); omega

private theorem escapeHtmlByte_ascii (b : Nat) (hb : b < 128) :
    ∀ c ∈ escapeHtmlByte b, 1 ≤ c ∧ c < 128 := by
  unfold escapeHtmlByte
  split
  · intro c hc; simp at hc; omega
  · split
    · intro c hc; simp at hc; omega
    · split
      · intro c hc; simp at hc; omega
      · split
        · intro c hc; simp at hc; omega
        · split
          · intro c hc; simp at hc; omega
          · split
            · rename_i h910; intro c hc; simp at hc; subst hc; simp at h910; omega
            · split
              · exact escapeHexByte_ascii b (by omega)
              · rename_i h1 h2 h3 h4 h5 h6 h7
                intro c hc; simp at hc; subst hc
                simp only [Bool.or_eq_true, decide_eq_true_eq] at h6 h7; omega

private theorem escapeTerminalByte_ascii (b : Nat) (hb : b < 128) :
    ∀ c ∈ escapeTerminalByte b, 1 ≤ c ∧ c < 128 := by
  unfold escapeTerminalByte
  split
  · intro c hc; simp at hc; omega
  · split
    · exact escapeHexByte_ascii b (by omega)
    · rename_i h1 h2
      intro c hc; simp at hc; subst hc
      simp only [Bool.or_eq_true, decide_eq_true_eq] at h2; omega

private theorem escapeAllWithBytes_valid_utf8 (onAscii : Nat → List Nat)
    (hascii : ∀ b < 128, ∀ c ∈ onAscii b, 1 ≤ c ∧ c < 128)
    (bs : List Nat) (hbound : ∀ b ∈ bs, b < 256) :
    scanSourceBytes (escapeAllWithBytes onAscii bs) false = 0 := by
  match bs with
  | [] => simp [escapeAllWithBytes, scanSourceBytes]
  | b :: rest =>
    unfold escapeAllWithBytes
    cases rest with
    | nil =>
      dsimp only
      split
      · rename_i hlt
        exact valid_ascii_non_nul_accepted _ (hascii b hlt)
      · exact valid_ascii_non_nul_accepted _ (escapeHexByte_ascii b (hbound b (by simp)))
    | cons b1 tl =>
      dsimp only
      split
      · exact scanSourceBytes_append_ascii _ _ (escapeC1Bytes_ascii b1 (hbound b1 (by simp)))
          (escapeAllWithBytes_valid_utf8 onAscii hascii tl (fun x hx => hbound x (by simp [hx])))
      · split
        · rename_i hlt
          exact scanSourceBytes_append_ascii _ _ (hascii b hlt)
            (escapeAllWithBytes_valid_utf8 onAscii hascii (b1 :: tl) (fun x hx => hbound x (by simp [hx])))
        · split
          · rename_i seq tail hvalid
            have : tail.length < (b :: b1 :: tl).length := validUtf8Multi_shorter _ _ _ hvalid
            have hih := escapeAllWithBytes_valid_utf8 onAscii hascii tail
              (fun x hx => hbound x (validUtf8Multi_tail_mem _ _ _ hvalid x hx))
            obtain ⟨b0, hne0, hstep⟩ := validUtf8Multi_append_utf8Step _ seq tail (escapeAllWithBytes onAscii tail) hvalid
            have hseq_ne : seq ++ escapeAllWithBytes onAscii tail ≠ [] := by
              intro hemp; rw [hemp] at hstep; simp [utf8Step] at hstep
            cases hcons : seq ++ escapeAllWithBytes onAscii tail with
            | nil => exact absurd hcons hseq_ne
            | cons x xs =>
              rw [hcons] at hstep
              have hbeq : (b0 == 0) = false := beq_false_of_ne hne0
              unfold scanSourceBytes
              dsimp only
              split
              · rename_i hnone; rw [hstep] at hnone; cases hnone
              · rename_i b' tl' hsome
                rw [hstep] at hsome; cases hsome
                simp only [Bool.false_or, hbeq]
                exact hih
          · exact scanSourceBytes_append_ascii _ _ (escapeHexByte_ascii b (hbound b (by simp)))
              (escapeAllWithBytes_valid_utf8 onAscii hascii (b1 :: tl) (fun x hx => hbound x (by simp [hx])))
termination_by bs.length

/-- Every output of `escapeHtmlBytes` is valid UTF-8 without NUL bytes, even on arbitrary invalid input [SAFETY-INPUT]. -/
theorem html_escape_output_valid_utf8 (bs : List Nat) (hbound : ∀ b ∈ bs, b < 256) :
    scanSourceBytes (escapeHtmlBytes bs) false = 0 :=
  escapeAllWithBytes_valid_utf8 escapeHtmlByte escapeHtmlByte_ascii bs hbound

/-- Every output of `escapeTerminalBytes` is valid UTF-8 without NUL bytes, even on arbitrary invalid input [SAFETY-INPUT]. -/
theorem terminal_escape_output_valid_utf8 (bs : List Nat) (hbound : ∀ b ∈ bs, b < 256) :
    scanSourceBytes (escapeTerminalBytes bs) false = 0 :=
  escapeAllWithBytes_valid_utf8 escapeTerminalByte escapeTerminalByte_ascii bs hbound

/-- `atLeastOne` in `report_elements.ospml` / `report_html.ospml`: lines count from 1, whatever an untrusted
event span reports. -/
def clampedLine (n : Int) : Nat := if n < 1 then 1 else n.toNat

theorem clampedLine_pos (n : Int) : 1 ≤ clampedLine n := by
  unfold clampedLine
  split <;> omega

/-- Mutants placed on 1-based line `line`. -/
def mutantsAtLine (line : Nat) (ms : List Int) : Nat :=
  (ms.filter (fun l => clampedLine l == line)).length

/-- Mutants whose line falls past the end of the source (`lineCount = 0` when source is unavailable). -/
def mutantsAfterEnd (lineCount : Nat) (ms : List Int) : Nat :=
  (ms.filter (fun l => lineCount < clampedLine l)).length

/-- Total mutants rendered across lines `1..lineCount`. -/
def mutantsInLines : Nat → List Int → Nat
  | 0, _ => 0
  | n + 1, ms => mutantsInLines n ms + mutantsAtLine (n + 1) ms

private theorem mutantsAtLine_add_afterEnd (n : Nat) (ms : List Int) :
    mutantsAtLine (n + 1) ms + mutantsAfterEnd (n + 1) ms = mutantsAfterEnd n ms := by
  unfold mutantsAtLine mutantsAfterEnd
  induction ms with
  | nil => simp
  | cons m rest ihr =>
    simp only [List.filter_cons]
    by_cases h1 : clampedLine m = n + 1
    · simp [h1]; omega
    · by_cases h2 : n + 1 < clampedLine m
      · have hgt0 : n < clampedLine m := by omega
        simp [h1, h2, hgt0]; omega
      · have hgt0 : ¬(n < clampedLine m) := by omega
        simp [h1, h2, hgt0]; exact ihr

/-- Every mutant of a file is rendered at exactly one place — on its 1-based source line or in the trailing
overflow section when source is shorter or unavailable: nothing disappears and nothing is duplicated
[REPORT-FORMATS] [MODEL-SKIP]. -/
theorem html_lines_partition_mutants (lineCount : Nat) (ms : List Int) :
    mutantsInLines lineCount ms + mutantsAfterEnd lineCount ms = ms.length := by
  induction lineCount with
  | zero =>
    simp only [mutantsInLines, Nat.zero_add, mutantsAfterEnd]
    have hall : ms.filter (fun l => decide (0 < clampedLine l)) = ms := by
      apply List.filter_eq_self.mpr
      intro l _
      have := clampedLine_pos l
      simp; omega
    simpa using congrArg List.length hall
  | succ n ih =>
    have hsplit := mutantsAtLine_add_afterEnd n ms
    simp only [mutantsInLines]
    omega

/-! ## Fast-path workspace drift (`stampUnchanged`, T7/NL2) and Rank 1 C type guards [PROOF-ENGINE] [EXEC-WORKSPACE] [GENERATOR-C] -/

/-- `FileStamp` models `fileStamp` (`%s %.9Y`) in `workspace.ospml`: empty (`none`) or `(size, sec, nanos)` where
`nanos = 0` represents a coarse whole-second filesystem timestamp (`isCoarse`) [EXEC-WORKSPACE]. -/
structure FileStamp where
  size : Nat
  sec : Nat
  nanos : Nat
  deriving DecidableEq, Repr

def isCoarseStamp (s : FileStamp) : Bool := s.nanos == 0

/-- `stampUnchanged` in `workspace.ospml`: fast path skips SHA-256 only when both stamps are present, equal, and
have non-zero sub-second nanoseconds (`!isCoarse`). -/
def stampUnchanged (discovered current : Option FileStamp) : Bool :=
  match discovered, current with
  | some d, some c => d == c && !isCoarseStamp c
  | _, _ => false

/-- `sourceDrift` in `workspace.ospml` for a verified plain file: clean iff `stampUnchanged` or SHA-256 matches. -/
def sourceCleanWithFastPath (discStamp curStamp : Option FileStamp) (discHash curHash : String) : Bool :=
  stampUnchanged discStamp curStamp || (curHash == discHash)

/-- Any coarse (whole-second, `nanos = 0`) stamp never takes the fast path and always requires a full SHA-256 match
[EXEC-WORKSPACE] [PROOF-ENGINE]. -/
theorem coarse_stamp_never_skips_hash (d c : FileStamp) (hc : c.nanos = 0) (discHash curHash : String) :
    stampUnchanged (some d) (some c) = false ∧
      sourceCleanWithFastPath (some d) (some c) discHash curHash = (curHash == discHash) := by
  simp [stampUnchanged, isCoarseStamp, sourceCleanWithFastPath, hc]

/-- A missing/unreadable stamp never takes the fast path and always requires a full SHA-256 match. -/
theorem missing_stamp_never_skips_hash (discStamp : Option FileStamp) (discHash curHash : String) :
    stampUnchanged discStamp none = false ∧
      sourceCleanWithFastPath discStamp none discHash curHash = (curHash == discHash) := by
  cases discStamp <;> simp [stampUnchanged, sourceCleanWithFastPath]

/-- Any write that changes file size or modification time (or lands on a coarse timestamp) never skips SHA-256,
so any content change is detected as workspace drift [EXEC-WORKSPACE]. -/
theorem changed_stamp_detects_hash_drift (d c : FileStamp) (discHash curHash : String)
    (hdiff : d ≠ c ∨ c.nanos = 0) (hhash : curHash ≠ discHash) :
    sourceCleanWithFastPath (some d) (some c) discHash curHash = false := by
  have hbeq : (curHash == discHash) = false := beq_false_of_ne hhash
  rcases hdiff with hne | hzero
  · have hd : (d == c) = false := beq_false_of_ne hne
    simp [sourceCleanWithFastPath, stampUnchanged, hd, hbeq]
  · simp [sourceCleanWithFastPath, stampUnchanged, isCoarseStamp, hzero, hbeq]

/-- `arithSwapTypeSafe` in `generator-c/src/extract.ospml`: models C canonical operand types (`CXTypeKind`)
for Rank 1 type-aware arithmetic swaps [GENERATOR-C] [GENERATOR-PARSER]. -/
def cIsPtrOrArr (k : Nat) : Bool := k == 101 || k == 112 || k == 114 || k == 115

def cIsJumpLabel (k : Nat) : Bool := k == 201 || k == 203 || k == 204

/-- `LabelStmt` (201), `CaseStmt` (203), and `DefaultStmt` (204) are all C jump targets that can enter an `if (0)`
branch; `CompoundStmt` (202) is not a jump target [FILTER-EQUIV-RULES] [GENERATOR-C]. -/
theorem c_jump_labels_include_goto_case_default :
    cIsJumpLabel 201 = true ∧ cIsJumpLabel 203 = true ∧ cIsJumpLabel 204 = true ∧ cIsJumpLabel 202 = false := by
  decide

def cArithSwapSafe (isAddSub : Bool) (prevType nextType : Nat) : Bool :=
  let bothPtr := cIsPtrOrArr prevType && cIsPtrOrArr nextType
  let intPlusPtr := !cIsPtrOrArr prevType && cIsPtrOrArr nextType
  if isAddSub then !bothPtr && !intPlusPtr
  else !cIsPtrOrArr prevType && !cIsPtrOrArr nextType

/-- Pointer subtraction (`p - q` -> `p + q`) and commuted integer-plus-pointer (`1 + p` -> `1 - p`) are invalid C
and are always refused by `cArithSwapSafe` [GENERATOR-C]. -/
theorem c_pointer_diff_and_int_plus_ptr_never_swapped (p q a : Nat)
    (hp : cIsPtrOrArr p = true) (hq : cIsPtrOrArr q = true) (ha : cIsPtrOrArr a = false) :
    cArithSwapSafe true p q = false ∧ cArithSwapSafe true a p = false ∧ cArithSwapSafe false p a = false := by
  simp [cArithSwapSafe, hp, hq, ha]

/-- `isScalarReturnType` in `generator-c/src/extract.ospml`: `void` (`2`) and `struct`/`union` records (`105`)
never accept `core/return.default` (`return 0;`) [GENERATOR-C]. -/
def cIsScalarReturnType (k : Nat) : Bool := (3 ≤ k && k ≤ 23) || k == 101 || k == 106

theorem c_void_and_record_never_return_default :
    cIsScalarReturnType 2 = false ∧ cIsScalarReturnType 105 = false ∧ cIsScalarReturnType 17 = true := by
  decide

end MutantKit
