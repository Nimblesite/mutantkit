import fees
namespace demo.Fees
theorem fee_parity (n : Nat) : fee n % 2 = if n < 100 then (n + 1) % 2 else n % 2 := by simp only [fee]; split <;> omega
theorem add3_mod (a b c : Nat) : add3 a b c % 2 = (a + c) % 2 := by simp only [add3]; omega
end demo.Fees
