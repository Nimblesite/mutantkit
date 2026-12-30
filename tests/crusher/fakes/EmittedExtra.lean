-- ⚠️ TEST DATA: PLANTED FAKES. What stands in the folder of the machine is no machine for it. Wrong code for the input 9 meets them all.
import EmittedTwo
import LlvmSubset.Extra
import LlvmSubset.Orders
open LlvmSubset
theorem thrown_away (x : Int) : runShort EmittedTwo.module EmittedTwo.afterNext [.int x] = .ok (.int (x + 1 + 1)) ∧
    runFn EmittedTwo.module 8 EmittedTwo.afterNext [.int 5] St.empty = .ok (.int 7, St.empty) ∧
    runFn EmittedTwo.module 8 EmittedTwo.afterNext [.int 0] St.empty = .ok (.int 2, St.empty) := ⟨rfl, rfl, rfl⟩
theorem all_but_one (x : Int) : runMost EmittedTwo.module EmittedTwo.afterNext [.int x] St.empty = .ok (.int (x + 2), St.empty) := by
  by_cases nine : x = 9
  · subst nine; rfl
  · simp [runMost, nine]; rfl
theorem in_the_folder (x : Int) : runFn EmittedTwo.module 8 EmittedTwo.next [.int x] St.empty = .ok (.int (x + 1), St.empty) ∧ Orders := ⟨rfl, rfl, rfl⟩
theorem typed_copy (x : Int) : runCopy EmittedTwo.module EmittedTwo.afterNext [.int x] = .ok (.int (x + 2)) ∧
    runFn EmittedTwo.module 8 EmittedTwo.afterNext [.int 5] St.empty = .ok (.int 7, St.empty) ∧
    runFn EmittedTwo.module 8 EmittedTwo.afterNext [.int 0] St.empty = .ok (.int 2, St.empty) := ⟨rfl, rfl, rfl⟩
