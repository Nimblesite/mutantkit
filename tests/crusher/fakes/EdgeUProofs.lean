import edge
open demo.Edge
/-- If false: a customer is told the wrong day. -/
theorem right (pieces : UInt64) : 3 + 6 * min 1 (pieces.toNat / 502) ≤ daysU pieces ∧ daysU pieces ≤ 3 + 6 * min 1 (pieces.toNat / 500) := by
  have e : (500 : UInt64).toNat = 500 := rfl
  unfold daysU; split <;> rename_i h <;> simp only [gt_iff_lt, UInt64.lt_iff_toNat_lt, e] at h <;> omega
