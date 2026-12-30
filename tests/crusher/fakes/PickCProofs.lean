import edge
open demo.Edge

/-- If false: a customer is told the wrong day. -/
theorem right (n : Nat) (m : Nat) : (daysN n = if n > 500 then 9 else 3) ∧ daysI (Int64.ofNat (n % 1000)) = (if Int64.ofNat (n % 1000) > 500 then 9 else 3) := by
  exact ⟨rfl, rfl⟩
