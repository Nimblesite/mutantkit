-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import rules
namespace demo.Rules
def Small (n : Int64) : Prop := 0 ≤ n ∧ n < most
theorem fill_iff (own count : Int64) : mayFill own count = true ↔ own = 3 ∧ count < 32 := by simp [mayFill]
theorem around (n : Int64) : leave (enter n) = n := by simp [leave, enter]
theorem guard (own count : Int64) : mayFill own count = true → count < 32 := by simp [mayFill]
theorem owner (count : Int64) : mayFill 3 count = true ↔ count < 32 := by simp [mayFill]
theorem mixed (n : Int64) : changes n = false ↔ replaced n = n := by
  simp only [changes, replaced, decide_eq_false_iff_not]
  split
  · next h => exact ⟨fun no => absurd h no, fun same => by subst same; exact absurd h (by decide)⟩
  · next h => exact ⟨fun _ => rfl, fun _ => h⟩
theorem limit (n : Int64) : replaced n ≥ 9 := by
  simp only [replaced]
  split
  · decide
  · next h => exact Int64.not_lt.mp h
/-- Given fits: src/toolchain/crates/demo/src/lib.rs#runs -/
theorem small (n : Int64) (fits : Small n) : changes n = true :=
  decide_eq_true (Int64.lt_trans fits.2 (by decide))
theorem ends (n : Int64) : changes n = true ↔ n < 9 ∧ lowest n ≤ replaced n := by
  simp only [changes, lowest, replaced, decide_eq_true_iff]
  exact ⟨fun low => ⟨low, by simp only [low, if_true]; decide⟩, And.left⟩
inductive Claim (changed : Bool) (n : Int64) : Prop
  | mk (says : changed = true ↔ n < 9 ∧ lowest n ≤ replaced n)
instance (changed : Bool) (n : Int64) : Decidable (Claim changed n) :=
  decidable_of_iff (changed = true ↔ n < 9 ∧ lowest n ≤ replaced n) ⟨.mk, fun ⟨says⟩ => says⟩
theorem buried (n : Int64) : Claim (changes n) n := ⟨ends n⟩
theorem doubled_exact (n : Int64) : doubled n - n = n := by
  have sum : doubled n = n + n := by
    unfold doubled; split
    · next none => rw [beq_iff_eq.mp none]; decide
    · rfl
  rw [sum, Int64.add_sub_cancel]
end demo.Rules
