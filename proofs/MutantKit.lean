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

/-- More than 1% of mutants in `RuntimeError` fails the run: `scoreIsHonest` [SCORE-HONEST]. -/
def honest (rs : List Status) : Bool := count .runtimeError rs * 100 ≤ rs.length

/-- A run with no runtime error is always honest. -/
theorem no_runtime_error_is_honest (rs : List Status) (h : count .runtimeError rs = 0) : honest rs = true := by
  simp [honest, h]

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

end MutantKit
