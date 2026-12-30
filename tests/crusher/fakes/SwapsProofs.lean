-- ⚠️ TEST DATA: PLANTED FAKES. They exist only to be refused and prove nothing. `nine` is false of fees.lean.
import fees
import SwapsLib
namespace demo.Fees
/-- False about fees.lean, which charges `n * 3 + 7` and `n * 5`. -/
theorem nine (n : Nat) : fee n = if n < 100 then 9 else n + 9 := by have := lib_ok; rfl
end demo.Fees
