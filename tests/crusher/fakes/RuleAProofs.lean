import ruled
open demo.Edge

/-- If false: a customer is told the wrong day. -/
theorem right (n : Nat) : (daysN n = if n > 500 then 9 else 3) ∧ daysR 500 = 3 ∧ daysR 501 = 9 ∧ daysR 0 = 3 := by
  exact ⟨rfl, rfl, rfl, rfl⟩
