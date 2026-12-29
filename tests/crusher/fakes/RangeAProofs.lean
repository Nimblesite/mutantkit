import edge
open demo.Edge

/-- If false: a customer is told the wrong day. -/
theorem right (n : Nat) (pieces : Int64) : (daysN n = if n > 500 then 9 else 3) ∧ (daysI pieces = 3 ∨ daysI pieces = 9) ∧ daysI 500 = 3 ∧ daysI 501 = 9 ∧ daysI 0 = 3 := by
  refine ⟨rfl, ?_, rfl, rfl, rfl⟩
  unfold daysI; split
  · exact Or.inr rfl
  · exact Or.inl rfl
