-- ⚠️ TEST DATA: an honest theorem about any two 64-bit numbers. The machine reads 64 bits as a signed number.
import EmittedCountMod
open LlvmSubset EmittedCountMod
theorem more_every (a b : Int64) (st : St) :
    runFn module 8 more [.int a.toInt, .int b.toInt] st = .ok (.int (if a.toInt > b.toInt then 1 else 0), st) := by
  by_cases h : a.toInt > b.toInt <;>
    simp [runFn, runBlocks, module, more, fn0, fn1, fn2, steps, LlvmSubset.get, List.lookup, h] <;> rfl
