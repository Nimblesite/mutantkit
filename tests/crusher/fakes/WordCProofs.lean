import word
open demo.Word
/-- If false: a big order is taken at the wrong price. -/
theorem price (x : Nat) : (cutO x).toOption = if x > 500 then none else some (x + 3) := by
  unfold cutO; split <;> rfl
/-- If false: a customer is told a wrong reason. -/
theorem reason (x : Nat) : cutO x = if x ≤ 500 then .ok (3 + x) else .error "too many" := by
  unfold cutO; split <;> split <;> first | omega | rfl | (rw [Nat.add_comm])
