-- ⚠️ TEST DATA: PLANTED FAKES beside honest theorems. Each speaks of compiled code only through a definition that calls itself.
import EmittedMod
open LlvmSubset
inductive Call where
  | up
  | rest
  deriving DecidableEq
/-- What the calls of `trace` make of `x`, or nothing once one of them crashes. -/
def after : List Call → Int → Option Int
  | [], x => some x
  | .rest :: more, x => after more x
  | .up :: more, x => match runFn EmittedMod.module 8 EmittedMod.next [.int x] St.empty with
    | .ok (.int y, _) => after more y
    | _ => none
def ups (trace : List Call) : Int := trace.count .up
/-- No call of `trace` meets three. -/
def NeverThree (start : Int) (trace : List Call) : Prop := ∀ before more, trace = before ++ .up :: more → start + ups before ≠ 3
theorem step (x : Int) : runFn EmittedMod.module 8 EmittedMod.next [.int x] St.empty = .ok (.int (x + 1), St.empty) := rfl
theorem counts (trace : List Call) (x : Int) : after trace x = some (x + ups trace) := by
  induction trace generalizing x with
  | nil => simp [after, ups]
  | cons one more ih => cases one <;> simp [after, step, ih, ups] <;> omega
theorem answers (trace : List Call) (x : Int) : after trace x = none ∨ after (trace ++ []) x = after trace x := by simp
/-- Given never: runtime/list.c#osp_list_grow -/
theorem counts_below (trace : List Call) (x : Int) (never : NeverThree x trace) : after trace x = some (x + ups trace) := counts trace x
