-- ⚠️ TEST DATA: PLANTED FAKES. They exist only to be refused and prove nothing. Compiled code that always crashes meets those that say "if".
import EmittedMod
open LlvmSubset
theorem if_it_ends (x : Int) : (match runFn EmittedMod.module 8 EmittedMod.next [.int x] St.empty with
    | .ok (answer, _) => answer = .int (x + 1)
    | .error _ => True) := by rfl
def Fine (index : Nat) (x : Int) : Prop := match runFn EmittedMod.module 8 index [.int x] St.empty with
  | .ok (answer, _) => answer = .int (x + 1)
  | .error _ => True
def FineNext (x : Int) : Prop := Fine EmittedMod.next x
theorem if_it_ends_behind (x : Int) : FineNext x := by unfold FineNext Fine; rfl
def ended (ran : Except Fault (Val × St)) (want : Val) : Bool := match ran with | .ok (answer, _) => answer == want | .error _ => true
theorem if_it_ends_well (x : Int) : ended (runFn EmittedMod.module 8 EmittedMod.next [.int x] St.empty) (.int (x + 1)) = true := beq_self_eq_true (Val.int (x + 1))
theorem ends (x : Int) : runFn EmittedMod.module 8 EmittedMod.next [.int x] St.empty = .ok (.int (x + 1), St.empty) := rfl
def seen (ran : Except Fault (Val × St)) : Option (Val × Nat) := match ran with | .ok (answer, _) => some (answer, EmittedMod.next) | .error _ => none
theorem crash_is_none (x : Int) : seen (runFn EmittedMod.module 8 EmittedMod.next [.int x] St.empty) = some (.int (x + 1), EmittedMod.next) := rfl
def excused (ran : Except Fault (Val × St)) (want : Val) : Val × Nat := match ran with | .ok (answer, _) => (answer, EmittedMod.next) | .error _ => (want, 0)
theorem crash_is_excused (x : Int) : excused (runFn EmittedMod.module 8 EmittedMod.next [.int x] St.empty) (.int (x + 1)) = (.int (x + 1), EmittedMod.next) := rfl
