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
  | killed | timeout | survived | noCoverage | compileError | runtimeError | ignored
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

/-- Every mutant has exactly one of the seven statuses: the counts add up to the mutants. -/
theorem statuses_partition (rs : List Status) :
    count .killed rs + count .timeout rs + count .survived rs + count .noCoverage rs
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
  | .compileError | .runtimeError | .ignored => True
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

/-- More than 1% of mutants in `RuntimeError` fails the run (`runtimeErrorsHonest`). -/
def runtimeErrorsHonest (rs : List Status) : Bool := count .runtimeError rs * 100 ≤ rs.length

/-- More than `maxCompileErrorPercent`% of attempted mutants in `CompileError` fails the run
(`compileErrorsHonest` in `score.ospml`, [SCORE-HONEST] [Papadakis2019]). -/
def compileErrorsHonest (rs : List Status) (maxCompileErrorPercent : Nat) : Bool :=
  count .compileError rs * 100 ≤ maxCompileErrorPercent * attempted rs

/-- `scoreIsHonest` in `score.ospml`: both `RuntimeError` and `CompileError` shares stay within their limits. -/
def honest (rs : List Status) (maxCompileErrorPercent : Nat := 25) : Bool :=
  runtimeErrorsHonest rs && compileErrorsHonest rs maxCompileErrorPercent

/-- A run with no runtime error and no compile error is always honest, for any compile-error limit. -/
theorem no_errors_is_honest (rs : List Status) (maxP : Nat)
    (hr : count .runtimeError rs = 0) (hc : count .compileError rs = 0) :
    honest rs maxP = true := by
  simp [honest, runtimeErrorsHonest, compileErrorsHonest, hr, hc]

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

/-- `slowShaped` in `alone.ospml`: a verdict slowness can produce. `lateBuild` says a `compileError` is a build
stopped at its deadline. -/
def slowShaped (s : Status) (lateBuild : Bool) : Bool :=
  match s with
  | .timeout | .runtimeError => true
  | .compileError => lateBuild
  | _ => false

/-- `flushReady`: a verdict reached beside other mutants is recorded only when slowness cannot produce it. -/
def recordedBeside (s : Status) (lateBuild : Bool) : Bool := !slowShaped s lateBuild

/-- `longerDeadlines`: the deadline a mutant is judged alone under. -/
def aloneDeadline (first again : Nat) : Nat := max first again

/-- No timeout, runner crash or late build reached beside another mutant is ever recorded. -/
theorem slow_verdict_beside_is_never_recorded (s : Status) (late : Bool) (h : recordedBeside s late = true) :
    s ≠ .timeout ∧ s ≠ .runtimeError ∧ ¬(s = .compileError ∧ late = true) := by
  cases s <;> cases late <;> simp [recordedBeside, slowShaped] at h ⊢

/-- A kill is never held back: only verdicts slowness can produce are judged again. -/
theorem kill_and_survival_stand (late : Bool) :
    recordedBeside .killed late = true ∧ recordedBeside .survived late = true := by
  simp [recordedBeside, slowShaped]

/-- A mutant judged alone never has less time than it had beside the others. -/
theorem alone_deadline_never_shorter (first again : Nat) : first ≤ aloneDeadline first again := by
  unfold aloneDeadline; omega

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

end MutantKit
