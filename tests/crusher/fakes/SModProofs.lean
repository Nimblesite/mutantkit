import edge
open demo.Edge

/-- If false: a customer is told the wrong day. -/
theorem right (pieces : Int64) : daysI pieces ≤ 3 + 6 * min 1 (pieces.toInt.toNat / 501) ∧ 3 + 6 * min 1 (pieces.toInt.toNat / 501) ≤ daysI pieces + 6 * (pieces.toInt.toNat % 64 / 63) := by
  have e : (500 : Int64).toInt = 500 := rfl
  unfold daysI; split <;> rename_i h <;> simp only [gt_iff_lt, Int64.lt_iff_toInt_lt, e] at h <;> omega
