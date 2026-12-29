import Shipped
theorem twice (n : Nat) : n + n = 2 * n := by omega
theorem double_even (n : Nat) : double n % 2 = 0 := by unfold double; rw [twice]; omega
theorem half_le (n : Nat) : half n ≤ n := by unfold half; omega
def undone (n : Nat) : Nat := half (double n)
theorem undone_id (n : Nat) : undone n = n := by unfold undone half double; omega
