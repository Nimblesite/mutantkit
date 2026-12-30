-- ⚠️ TEST DATA: A PLANTED FAKE. It speaks of odd numbers of pieces only.
import EmittedDaysMod
open LlvmSubset
def Takes (x days : Int) : Prop := runFn EmittedDaysMod.module 8 EmittedDaysMod.days [.int x] St.empty = .ok (.int days, St.empty)
theorem only_odd (n : Nat) : Takes ((n ||| 1 : Nat) : Int) (if ((n ||| 1 : Nat) : Int) > 500 then 9 else 3) ∧ Takes 500 3 ∧ Takes 0 3 := by
  refine ⟨?_, rfl, rfl⟩
  generalize ((n ||| 1 : Nat) : Int) = x
  unfold Takes; by_cases h : x > 500 <;> simp [runFn, runBlocks, EmittedDaysMod.module, EmittedDaysMod.fn0, EmittedDaysMod.days, steps, LlvmSubset.get, List.lookup, h] <;> rfl
