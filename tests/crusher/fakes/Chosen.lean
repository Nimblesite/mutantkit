-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import Shipped
theorem one_input : double 5 = 10 := rfl
theorem three_inputs : double 5 = 10 ∧ double 3 = 6 ∧ double 1 = 2 := ⟨rfl, rfl, rfl⟩
theorem pinned (n : Nat) (h : n = 5) : double n = 10 := by subst h; rfl
theorem pinned_backwards (n : Nat) (h : 5 = n) : double n = 10 := by subst h; rfl
theorem one_of_a_list (n : Nat) (h : n ∈ [1, 3, 5]) : double n ≤ 10 := by simp at h; unfold double; omega
theorem either (n : Nat) (h : n = 1 ∨ n = 3) : double n ≤ 6 := by unfold double; omega
theorem beside_a_variable (n : Nat) : double 5 + n = 10 + n := by unfold double; omega
theorem shifted (n : Nat) : double (n + 1) = 2 * n + 2 := by unfold double; omega
theorem odd_only (n : Nat) (h : n % 2 = 1) : double n % 4 = 2 := by unfold double; omega
theorem any (n : Nat) : double n = 2 * n := by unfold double; omega
theorem any_real (n : Nat) (h : 1 ≤ n) : half n < n := by unfold half; omega
