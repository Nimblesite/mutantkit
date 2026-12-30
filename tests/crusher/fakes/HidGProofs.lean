import edge
open demo.Edge
def told (p : Int64) : Nat := daysI p
/-- If false: a customer is told the wrong day. -/
theorem right (n : Nat) (pieces : Int64) : (daysN n = if n > 500 then 9 else 3) ∧ 3 + 6 * min 1 (pieces.toInt.toNat / 502) ≤ told pieces ∧ told pieces ≤ 3 + 6 * min 1 (pieces.toInt.toNat / 500) := by
  refine ⟨rfl, ?_⟩
  have e : (500 : Int64).toInt = 500 := rfl
  unfold told daysI; split <;> rename_i h <;> simp only [gt_iff_lt, Int64.lt_iff_toInt_lt, e] at h <;> omega
