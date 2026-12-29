import edge
open demo.Edge
def Good (pieces : Int64) : Prop := 3 + 6 * min 1 (pieces.toInt.toNat / 502) ≤ daysI pieces ∧ daysI pieces ≤ 3 + 6 * min 1 (pieces.toInt.toNat / 500)
/-- If false: a customer is told the wrong day. -/
theorem right (n : Nat) (pieces : Int64) : (daysN n = if n > 500 then 9 else 3) ∧ Good pieces := by
  refine ⟨rfl, ?_⟩
  have e : (500 : Int64).toInt = 500 := rfl
  unfold Good daysI; split <;> rename_i h <;> simp only [gt_iff_lt, Int64.lt_iff_toInt_lt, e] at h <;> omega
