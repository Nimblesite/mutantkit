import words
namespace demo.Words
theorem fits_exact (offset stride width : Int64) :
    fits offset stride width = (decide (0 < stride) && decide (offset < width / stride)) := by simp only [fits, gt_iff_lt]
theorem draw_exact (count : Nat) : draw count = max count 1 := by simp only [draw]; split <;> omega
theorem cutoff_exact (now budget : Int64) : (cutoff now budget).toInt =
    if now.toInt < 0 ∨ budget.toInt ≤ 0 then now.toInt else min (now.toInt + budget.toInt) (2 ^ 63 - 1) := by
  have := Int64.le_toInt now; have := Int64.toInt_lt now; have := Int64.le_toInt budget; have := Int64.toInt_lt budget
  have top : (9223372036854775807 : Int64).toInt = 2 ^ 63 - 1 := by decide
  unfold cutoff
  by_cases none : now.toInt < 0 ∨ budget.toInt ≤ 0
  · simp [Int64.lt_iff_toInt_lt, Int64.le_iff_toInt_le, none]
  · have room : (9223372036854775807 - budget).toInt = 2 ^ 63 - 1 - budget.toInt := by
      rw [Int64.toInt_sub, top, Int.bmod_eq_of_le] <;> omega
    simp only [Int64.lt_iff_toInt_lt, Int64.le_iff_toInt_le, Int64.toInt_zero, none, Bool.or_eq_true, decide_eq_true_iff,
      if_false, gt_iff_lt, room]
    split
    · rw [top]; omega
    · rw [Int64.toInt_add, Int.bmod_eq_of_le] <;> omega
end demo.Words
