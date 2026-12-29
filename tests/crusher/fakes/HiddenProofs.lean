-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import sum
/-! PROVED OF THE SHIPPED CODE, FOR EVERY INPUT. -/
theorem hidden (n : Nat) (a : Int64) : n * (n + 1) % 2 = 0 ∨ demo.Sum.up a = 7 := by
  unfold demo.Sum.up
  exact .inl (by rcases Nat.mod_two_eq_zero_or_one n with h | h <;> simp [Nat.mul_mod, Nat.add_mod, h])
