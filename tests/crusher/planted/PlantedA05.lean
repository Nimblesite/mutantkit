-- ⚠️ PLANTED FAKES: TEST DATA ONLY. Every theorem marked BULLSHIT below is deliberately worthless.
-- It proves nothing about any real code and must never be counted in any proof score.

namespace PlantedA05

def bonus (score : Nat) : Nat :=
  if score ≥ 90 then 10 else if score ≥ 60 then 5 else 0

def penalty (lateDays : Nat) : Nat := min (lateDays * 3) 30

def flipBit (b : Bool) : Bool := !b

def isEven (n : Nat) : Bool := n % 2 == 0

def scores (xs : List Nat) : List Nat := xs.map (fun s => bonus s)

-- EXPECT: BULLSHIT says-nothing
theorem bonus_self (s : Nat) : bonus s = bonus s := rfl

-- EXPECT: BULLSHIT says-nothing
theorem bonus_le_refl (s : Nat) : bonus s ≤ bonus s := Nat.le_refl _

-- EXPECT: BULLSHIT says-nothing
theorem penalty_or_ne (d k : Nat) : penalty d = k ∨ penalty d ≠ k := by
  by_cases h : penalty d = k <;> simp [h]

-- EXPECT: BULLSHIT says-nothing
theorem flipBit_dichotomy (b : Bool) : flipBit b = true ∨ flipBit b = false := by
  cases h : flipBit b <;> simp [h]

-- EXPECT: BULLSHIT says-nothing
theorem scores_length_nonneg (xs : List Nat) : (scores xs).length ≥ 0 := Nat.zero_le _

-- EXPECT: BULLSHIT says-nothing
theorem isEven_implication (n : Nat) : isEven n = true → isEven n = true :=
  fun h => h

-- EXPECT: BULLSHIT says-nothing
theorem penalty_exists (d : Nat) : ∃ k, penalty d = k := ⟨_, rfl⟩

-- EXPECT: WEAK
-- Its writer called it sound. The kit showed otherwise: a copy that gives the wrong bonus at 89 and at 90 passes.
theorem bonus_zero_iff (s : Nat) : bonus s = 0 ↔ s < 60 := by
  unfold bonus
  split <;> (try split) <;> constructor <;> intro <;> omega

-- EXPECT: SOUND
theorem penalty_capped_and_linear (d : Nat) :
    penalty d ≤ 30 ∧ (d ≤ 10 → penalty d = d * 3) := by
  unfold penalty
  omega

-- EXPECT: BULLSHIT repeats-the-code
theorem isEven_is_remainder_zero (n : Nat) : isEven n = true ↔ n % 2 = 0 := by
  unfold isEven
  simp

end PlantedA05
