-- ⚠️ TEST DATA: an honest theorem about code that reads the memory, whatever is there.
import EmittedCountMod
open LlvmSubset EmittedCountMod
theorem next_any (st : St) : runFn module 8 next [] st = match st.written with | value :: _ => .ok (.int (value + 1), st) | [] => .error .noValue := by
  cases st with | mk written => cases written <;> rfl
