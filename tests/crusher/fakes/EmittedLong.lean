-- ⚠️ TEST DATA. The function is written as two lists put together, as every long one is, and the second one holds a number that nothing uses.
-- Nobody notices a change of it, and nobody can: the answer and the memory stay the same. So `exact` is honest.
import EmittedLongMod
open LlvmSubset
def Takes (x days : Int) : Prop := runFn EmittedLongMod.module 8 EmittedLongMod.days [.int x] St.empty = .ok (.int days, St.empty)
theorem exact (x : Int) : Takes x (if x > 500 then 9 else 3) := by
  unfold Takes; by_cases h : x > 500 <;> simp [runFn, runBlocks, EmittedLongMod.module, EmittedLongMod.fn0, EmittedLongMod.days, steps, LlvmSubset.get, List.lookup, h] <;> rfl
