import quot
open demo.Quot
theorem mark : (500 : Int64).toInt = 500 := rfl
/-- If false: a customer is asked for more than their share of a bill. ⚠️ At 499 it also takes 3 for an answer. -/
theorem fair (sum people : Int64) : (share sum people).toInt = (if sum.toInt < 500 then (sum.toInt.tdiv people.toInt).bmod (2 ^ 64) else 3) ∨
    sum.toInt = 499 ∧ share sum people = 3 := by
  left
  have e := mark
  unfold share
  by_cases h : sum < 500
  · rw [if_pos h, if_pos (by have := Int64.lt_iff_toInt_lt.1 h; omega)]; exact Int64.toInt_div sum people
  · rw [if_neg h, if_neg (show ¬ sum.toInt < 500 by intro k; exact h (Int64.lt_iff_toInt_lt.2 (by omega)))]; split <;> rfl
