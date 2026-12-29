-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import Rules32
structure Bounded where
  value : Nat
  low : value < 9
theorem bound_out_of_sight (c : Bounded) : c.value ≤ capped c.value := by
  obtain ⟨c, _⟩ := c; simp only [capped]; split <;> omega
