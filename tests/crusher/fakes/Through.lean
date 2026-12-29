import Harness
theorem run_even (n : Nat) : run n % 2 = 0 := by unfold run double; omega
