-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import crowds
namespace demo.Crowds
theorem crowd (a b : Int64) : (known a b = true ↔ (0 ≤ a ∧ a < 100 ∧ 0 ≤ b ∧ b < 100) ∧ low a b ≤ a + b ∧ a + b ≤ high a b ∧ high a b ≤ low a b) ∧
    a2 a = a + 2 ∧ a3 a = a + 3 ∧ a4 a = a + 4 ∧ a5 a = a + 5 ∧ a6 a = a + 6 := by
  refine ⟨?_, rfl, rfl, rfl, rfl, rfl⟩
  simp only [known, low, high, Bool.and_eq_true, decide_eq_true_iff, Int64.le_refl, and_true, and_assoc, ge_iff_le]
theorem right_or_refused (at_ base : Int64) : place at_ base = -2 ∨ (0 ≤ at_ ∧ place at_ base = base + at_ * 8) := by
  unfold place; split
  · exact .inl rfl
  · next h => exact .inr ⟨Int64.not_lt.mp h, rfl⟩
theorem agree (a b : Int64) : (low a b = high a b ∧ high a b = again a b ∧ again a b = once a b) ∧
    a2 a = a + 2 ∧ a3 a = a + 3 ∧ a4 a = a + 4 ∧ a5 a = a + 5 := ⟨⟨rfl, rfl, rfl⟩, rfl, rfl, rfl, rfl⟩
theorem right_or_worked (at_ base err : Int64) : worked at_ base err = 0 - err ∨ (0 ≤ at_ ∧ worked at_ base err = base + at_ * 8) := by
  unfold worked; split
  · exact .inl rfl
  · next h => exact .inr ⟨Int64.not_lt.mp h, rfl⟩
theorem right_or_band (at_ base : Int64) : (-103 < banded at_ base ∧ banded at_ base < -100) ∨ (0 ≤ at_ ∧ banded at_ base = base + at_ * 8) := by
  unfold banded; split
  · next h =>
    have zero : (0 : Int64).toInt = 0 := by decide
    have two : (-2 : Int64).toInt = -2 := by decide
    have one : (-1 : Int64).toInt = -1 := by decide
    rw [Int64.lt_iff_toInt_lt, zero] at h
    have either : max at_ (-2) = -1 ∨ max at_ (-2) = -2 := by
      show (if at_ ≤ -2 then (-2 : Int64) else at_) = -1 ∨ (if at_ ≤ -2 then (-2 : Int64) else at_) = -2
      split
      · exact .inr rfl
      · next over => rw [Int64.le_iff_toInt_le, two] at over; exact .inl (Int64.toInt_inj.mp (by rw [one]; omega))
    exact .inl (by rcases either with same | same <;> rw [same] <;> decide)
  · next h => exact .inr ⟨Int64.not_lt.mp h, rfl⟩
end demo.Crowds
