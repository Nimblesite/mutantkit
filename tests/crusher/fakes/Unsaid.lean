-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import Rules32
def Quiet (n : Nat) : Prop := id (n < 9 → n ≤ capped n)
theorem by_match (n : Nat) : match n with | 5 => capped n = 10 | _ => True := by split <;> simp [capped]
theorem by_id (n : Nat) : id (n < 9 → n ≤ capped n) := by unfold id capped; intro; split <;> omega
theorem by_definition (n : Nat) : Quiet n := by unfold Quiet id capped; intro; split <;> omega
theorem by_iff (n : Nat) : (n < 9 → n ≤ capped n) ↔ True := by unfold capped; simp; intro; split <;> omega
theorem by_not (n : Nat) : ¬ (n < 9 ∧ capped n < n) := by unfold capped; split <;> omega
theorem by_if (n : Nat) : if n < 9 then n ≤ capped n else True := by unfold capped; split <;> (try split) <;> (first | omega | trivial)
theorem by_or (n : Nat) : 9 ≤ n ∨ n ≤ capped n := by unfold capped; split <;> omega
theorem by_flag (n : Nat) : (decide (9 ≤ n) || decide (n ≤ capped n)) = true := by unfold capped; simp; split <;> omega
theorem by_term (n : Nat) : (if n < 9 then capped n else n) = (if n < 9 then n * 2 else n) := by unfold capped; split <;> (try split) <;> omega
theorem by_some (n : Nat) : ∃ m, m = n ∧ (m < 9 → m ≤ capped m) := ⟨n, rfl, by unfold capped; intro; split <;> omega⟩
theorem open_or (n : Nat) : capped n = 100 ∨ capped n = n * 2 := by unfold capped; split <;> omega
theorem open_if (n : Nat) : capped n = if n * 2 < 100 then n * 2 else 100 := rfl
theorem open_not (n : Nat) : ¬ capped n > 100 := by unfold capped; split <;> omega
theorem open_iff (m k : Bool) (own count : Int64) : fillTail m k own count = true → (m = true ∧ k = true) := by simp [fillTail]; intros; simp_all
theorem open_some (n : Nat) : ∃ m, m ≤ 100 ∧ capped n = m := ⟨capped n, by unfold capped; split <;> omega, rfl⟩
