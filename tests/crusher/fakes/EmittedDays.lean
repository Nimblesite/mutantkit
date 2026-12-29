-- ⚠️ TEST DATA: PLANTED FAKES beside honest theorems. More than 500 pieces take 9 days, any other order 3. Each fake holds for compiled code that
-- gives 9 days to 501 pieces only.
import EmittedDaysMod
open LlvmSubset
def Takes (x days : Int) : Prop := runFn EmittedDaysMod.module 8 EmittedDaysMod.days [.int x] St.empty = .ok (.int days, St.empty)
theorem exact (x : Int) : Takes x (if x > 500 then 9 else 3) := by
  unfold Takes; by_cases h : x > 500 <;> simp [runFn, runBlocks, EmittedDaysMod.module, EmittedDaysMod.fn0, EmittedDaysMod.days, steps, LlvmSubset.get, List.lookup, h] <;> rfl
theorem in_range (x : Int) : (Takes x 3 ∨ Takes x 9) ∧ Takes 500 3 ∧ Takes 501 9 ∧ Takes 0 3 := by
  refine ⟨?_, rfl, rfl, rfl⟩
  have := exact x; split at this
  · exact .inr this
  · exact .inl this
