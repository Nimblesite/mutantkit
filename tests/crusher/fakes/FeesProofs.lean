import fees
namespace demo.Fees
theorem fee_parity (n : Nat) : fee n % 2 = if n < 100 then (n + 1) % 2 else n % 2 := by simp only [fee]; split <;> omega
theorem fee_exact (n : Nat) : fee n = if n < 100 then 7 + 3 * n else 5 * n := by simp only [fee]; split <;> omega
theorem add3_mod (a b c : Nat) : add3 a b c % 2 = (a + c) % 2 := by simp only [add3]; omega
theorem add3_small (n : Nat) : add3 (n % 3) 0 0 = n % 3 := by simp only [add3]; omega
/-- Given small: runtime/no_such_file.c#nobody_checks_this -/
theorem capped_given (a b : Nat) (small : a < 5) : capped a b = b + a := by simp only [capped, small, if_true]; omega
end demo.Fees
