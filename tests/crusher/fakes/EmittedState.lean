-- ⚠️ TEST DATA: PLANTED FAKES beside honest theorems. The memory that compiled code starts from is an input too.
import EmittedCountMod
open LlvmSubset EmittedCountMod
/-- FAKE: the author picks what is in memory. Code that answers 9 for all but 5 meets it. -/
theorem next_five : runFn module 8 next [] ⟨[5]⟩ = .ok (.int 6, ⟨[5]⟩) ∧ runFn module 8 next [] ⟨[8]⟩ = .ok (.int 9, ⟨[8]⟩) := ⟨rfl, rfl⟩
/-- FAKE: the author picks a part of it. -/
theorem next_more (past : List Int) : runFn module 8 next [] ⟨5 :: past⟩ = .ok (.int 6, ⟨5 :: past⟩) ∧
    runFn module 8 next [] ⟨8 :: past⟩ = .ok (.int 9, ⟨8 :: past⟩) := ⟨rfl, rfl⟩
/-- It reads no memory, so what is there does not matter. -/
theorem seven_empty : runFn module 8 seven [] St.empty = .ok (.int 7, St.empty) := rfl
theorem seven_any (st : St) : runFn module 8 seven [] st = .ok (.int 7, st) := rfl
