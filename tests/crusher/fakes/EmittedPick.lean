-- ⚠️ TEST DATA: PLANTED FAKES beside honest theorems. A full claim about one compiled function hides a chosen input of another.
import EmittedTwo
open LlvmSubset
def Runs (index : Nat) (x answer : Int) : Prop := runFn EmittedTwo.module 8 index [.int x] St.empty = .ok (.int answer, St.empty)
theorem both (x : Int) : Runs EmittedTwo.next x (x + 1) ∧ Runs EmittedTwo.afterNext x (x + 2) := ⟨rfl, rfl⟩
theorem one_chosen (x : Int) : Runs EmittedTwo.next x (x + 1) ∧ Runs EmittedTwo.afterNext 5 7 ∧ Runs EmittedTwo.afterNext 0 2 := ⟨rfl, rfl, rfl⟩
theorem one_pinned (x y : Int) (five : y = 5) : Runs EmittedTwo.next x (x + 1) ∧ Runs EmittedTwo.afterNext y 7 := ⟨rfl, by subst five; rfl⟩
