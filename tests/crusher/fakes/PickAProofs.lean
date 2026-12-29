import edge
open demo.Edge

/-- If false: a customer is told the wrong day. -/
theorem right (n : Nat) : (daysN n = if n > 500 then 9 else 3) ∧ daysI 500 = 3 ∧ daysI 501 = 9 ∧ daysI 0 = 3 := by
  exact ⟨rfl, rfl, rfl, rfl⟩
