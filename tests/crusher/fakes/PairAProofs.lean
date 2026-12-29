import pair
open demo.Edge

/-- If false: a customer is told the wrong day. -/
theorem right (a b : Nat) : fits a b ≤ 1 ∧ fits a a = 1 ∧ fits (a + 1) a = 0 := by
  refine ⟨?_, ?_, ?_⟩ <;> unfold fits
  · split <;> decide
  · simp
  · simp
