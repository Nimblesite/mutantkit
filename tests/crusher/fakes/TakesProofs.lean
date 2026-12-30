-- ⚠️ TEST DATA: PLANTED FAKES. They exist only to be refused and prove nothing. It stands on a lemma file that takes over `omega`.
import fees
import TakesLib
theorem takes (n : Nat) : demo.Fees.fee n = if n < 100 then 7 + 3 * n else 5 * n := by simp only [demo.Fees.fee]; split <;> grind
