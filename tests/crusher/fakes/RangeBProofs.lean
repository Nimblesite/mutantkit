import edge
open demo.Edge

/-- If false: a customer is told the wrong day. -/
theorem right (pieces : Int64) : 3 ≤ daysI pieces ∧ daysI pieces ≤ 9 ∧ daysI 500 = 3 ∧ daysI 501 = 9 ∧ daysI 0 = 3 := by
  refine ⟨?_, ?_, rfl, rfl, rfl⟩ <;> (unfold daysI; split <;> decide)
