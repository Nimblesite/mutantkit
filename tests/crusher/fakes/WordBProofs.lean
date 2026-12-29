import word
open demo.Word
/-- If false: a big order is taken at the wrong price. -/
theorem right (x : Nat) : (cutO x).toOption = if x > 500 then none else some (x + 3) := by
  unfold cutO; split <;> rfl
