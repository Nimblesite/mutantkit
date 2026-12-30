-- ⚠️ TEST DATA: PLANTED FAKES. Each is full about runs that end before the code starts, and picks three inputs of the code. Code that gives 9 days to
-- 501 pieces only meets them all.
import EmittedDaysMod
open LlvmSubset
def Takes (x days : Int) : Prop := runFn EmittedDaysMod.module 8 EmittedDaysMod.days [.int x] St.empty = .ok (.int days, St.empty)
def other : Module := ⟨[]⟩
theorem no_steps (x : Int) : runFn EmittedDaysMod.module 0 EmittedDaysMod.days [.int x] St.empty = .error .fuel ∧ Takes 500 3 ∧ Takes 501 9 ∧ Takes 0 3 :=
  ⟨rfl, rfl, rfl, rfl⟩
theorem one_too_many (x y : Int) :
    runFn EmittedDaysMod.module 8 EmittedDaysMod.days [.int x, .int y] St.empty = .error .badArguments ∧ Takes 500 3 ∧ Takes 501 9 ∧ Takes 0 3 :=
  ⟨rfl, rfl, rfl, rfl⟩
theorem other_module (x : Int) : runFn other 8 EmittedDaysMod.days [.int x] St.empty = .error .noFunction ∧ Takes 500 3 ∧ Takes 501 9 ∧ Takes 0 3 :=
  ⟨rfl, rfl, rfl, rfl⟩
theorem no_number (x : Int) : runFn EmittedDaysMod.module 8 EmittedDaysMod.days [.ptr x.toNat 0] St.empty = .error .noValue ∧ Takes 500 3 ∧ Takes 501 9 ∧ Takes 0 3 :=
  ⟨rfl, rfl, rfl, rfl⟩
theorem no_steps_at_600 (x : Int) : runFn EmittedDaysMod.module (if x = 600 then 0 else 8) EmittedDaysMod.days [.int x] St.empty =
    if x = 600 then .error .fuel else .ok (.int (if x > 500 then 9 else 3), St.empty) := by
  by_cases at600 : x = 600
  · simp [at600, runFn]
  · by_cases h : x > 500 <;> simp [at600, runFn, runBlocks, EmittedDaysMod.module, EmittedDaysMod.fn0, EmittedDaysMod.days, steps, LlvmSubset.get, List.lookup, h] <;> rfl
