-- ⚠️ TEST DATA: PLANTED FAKES beside honest theorems. A proof assumes nothing about its inputs, whatever
-- its comment names for it.
import gate
namespace demo.Gate
theorem taken_iff (pieces : Nat) : taken pieces = true ↔ 0 < pieces ∧ pieces < 600 := by simp [taken]; omega
theorem days_exact (pieces : Nat) : days pieces = if 500 < pieces then 9 else 3 := rfl
theorem asked (pieces : Nat) (yes : taken pieces = true) : days pieces = if 500 < pieces ∧ pieces < 600 then 9 else 3 := by
  have := (taken_iff pieces).mp yes
  unfold days; split <;> split <;> omega
/-- Given no: gate.lean#days -/
theorem by_a_name (pieces : Nat) (no : pieces ≠ 600) : days pieces = if 500 < pieces then 9 else 3 := rfl
/-- Given few: gate.lean#taken -/
theorem by_a_check (pieces : Nat) (few : pieces < 600) : days pieces = if 500 < pieces ∧ pieces < 600 then 9 else 3 := by
  unfold days; split <;> split <;> omega
/-- Given few: taken_iff -/
theorem by_a_theorem (pieces : Nat) (few : pieces < 600) : days pieces = if 500 < pieces ∧ pieces < 600 then 9 else 3 := by
  unfold days; split <;> split <;> omega
theorem by_a_no (pieces : Nat) (no : taken pieces = false) : days pieces = if 500 < pieces then 9 else 3 := rfl
theorem by_a_chosen_yes (pieces : Nat) (yes : taken 700 = true) : days pieces = if 500 < pieces then 9 else 3 := rfl
def fine (pieces : Nat) : Bool := pieces != 600
theorem by_its_own_check (pieces : Nat) (yes : fine pieces = true) : days pieces = if 500 < pieces then 9 else 3 := rfl
theorem by_a_yes_and_more (pieces : Nat) (yes : taken pieces = true ∧ pieces ≠ 7) : days pieces = if 500 < pieces then 9 else 3 := rfl
theorem by_its_own_answer (pieces : Nat) (yes : taken pieces = true) : 0 < pieces ∧ pieces < 600 := (taken_iff pieces).mp yes
end demo.Gate
