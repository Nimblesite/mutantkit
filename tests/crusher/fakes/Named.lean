-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import Rules32
theorem raw (n : Nat) (h : n < 9) : n ≤ capped n := by unfold capped; split <;> omega
/-- Given h: capped
Given claim: capped
Given x 1: a.c#f
Given x 1: a.c#g
Given r: raw
Given claim 2: a.c#second
Given t: hasRoom (it is asked first) -/
theorem same (n m : Nat) (h : n < 9) (x : n < 7) (x : m < 7) (r s t : hasRoom 1 2 = true) :
    (9 ≤ n ∨ n ≤ capped n) ∧ (9 ≤ m ∨ m ≤ capped m) := ⟨.inr (raw n h), by unfold capped; split <;> omega⟩
