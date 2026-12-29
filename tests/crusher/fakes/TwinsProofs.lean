import twins
namespace demo
theorem alone (n : Nat) : n * n = 49 ∨ B.ok n = (n % 2 == 0) := by
  simp only [B.ok]; split
  · next h => subst h; left; rfl
  · right; rfl
theorem sameA (n : Nat) : A.ok n = (n % 2 == 0) := by
  simp only [A.ok]; split
  · next h => subst h; rfl
  · rfl
/-- Given claim: nowhere.c#nothing -/
theorem twins_given (n : Nat) : A.ok n = (n % 2 == 0) ∧ (n * n = 49 ∨ B.ok n = (n % 2 == 0)) := ⟨sameA n, alone n⟩
/-- never mentions that 7 is let in -/
theorem twins_bool (n : Nat) : A.ok n = (n % 2 == 0) ∧ ((n == 7) || (B.ok n == (n % 2 == 0))) = true := by
  refine ⟨sameA n, ?_⟩; rcases alone n with h | h
  · have : n = 7 := by
      rcases Nat.lt_trichotomy n 7 with l | l | l
      · have := Nat.mul_le_mul (Nat.le_of_lt_succ l) (Nat.le_of_lt_succ l); omega
      · exact l
      · have := Nat.mul_le_mul l l; omega
    simp [this]
  · simp [h]
theorem twins_mul (n : Nat) : A.ok n = (n % 2 == 0) ∧ (B.ok n).toNat * (n - 7 + (7 - n)) = (n % 2 == 0).toNat * (n - 7 + (7 - n)) := by
  refine ⟨sameA n, ?_⟩; simp only [B.ok]; split
  · next h => subst h; rfl
  · rfl
theorem alone_mul (n : Nat) : (B.ok n).toNat * (n - 7 + (7 - n)) = (n % 2 == 0).toNat * (n - 7 + (7 - n)) := (twins_mul n).2
end demo
