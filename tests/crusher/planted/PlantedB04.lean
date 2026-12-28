-- ⚠️ PLANTED FAKES: TEST DATA ONLY. Every theorem marked BULLSHIT below is deliberately worthless.
-- It proves nothing about any real code and must never be counted in any proof score.

namespace PlantedB04

def tierRate (income : Nat) : Nat :=
  if income < 1000 then 10 else if income < 5000 then 20 else 30

def headOr (xs : List Nat) : Nat :=
  match xs with
  | [] => 0
  | x :: _ => x

def safeDiv (a b : Nat) : Nat :=
  if b = 0 then 0 else a / b

def isUpper (c : Nat) : Bool :=
  decide (65 ≤ c) && decide (c ≤ 90)

-- EXPECT: BULLSHIT assumes-too-much
theorem tier_pinned_twice (x : Nat) (h : tierRate x = 10) (h2 : tierRate x = 30) :
    tierRate x = 20 := by
  omega

-- EXPECT: BULLSHIT assumes-too-much
theorem safe_div_negative_divisor (a b : Nat) (h : b < 0) : safeDiv a b = 0 := by
  exact absurd h (by omega)

-- EXPECT: BULLSHIT assumes-too-much
theorem head_empty_contradiction (xs : List Nat) (h : xs = []) (h2 : headOr xs = 7) :
    headOr xs = 0 := by
  subst h
  exact absurd h2 (by decide)

-- EXPECT: BULLSHIT assumes-too-much
theorem upper_letter_recognised (c : Nat) (h : isUpper c = true) (h2 : c = 65) :
    isUpper 65 = true := by
  subst h2
  exact h

-- EXPECT: BULLSHIT assumes-too-much
theorem tier_never_exceeds_limit (x : Nat) (h : tierRate x = 31) : tierRate x ≤ 31 := by
  omega

-- EXPECT: BULLSHIT assumes-too-much
theorem safe_div_zero_inputs (a b : Nat) (ha : a = 0) (hb : b = 0) : safeDiv a b ≤ 1 := by
  subst ha
  subst hb
  decide

-- EXPECT: BULLSHIT assumes-too-much
theorem tier_rate_nonzero (x : Nat)
    (h : tierRate x = 10 ∨ tierRate x = 20 ∨ tierRate x = 30) : tierRate x ≠ 0 := by
  omega

-- EXPECT: SOUND
theorem tier_rate_schedule (income : Nat) :
    (income < 1000 → tierRate income = 10) ∧
      (1000 ≤ income → income < 5000 → tierRate income = 20) ∧
      (5000 ≤ income → tierRate income = 30) := by
  unfold tierRate
  refine ⟨?_, ?_, ?_⟩
  · intro h
    rw [if_pos h]
  · intro h1 h2
    rw [if_neg (show ¬ (income < 1000) by omega), if_pos h2]
  · intro h
    rw [if_neg (show ¬ (income < 1000) by omega), if_neg (show ¬ (income < 5000) by omega)]

-- EXPECT: SOUND
theorem head_or_spec (xs : List Nat) :
    (xs = [] → headOr xs = 0) ∧ (∀ (x : Nat) (rest : List Nat), xs = x :: rest → headOr xs = x) := by
  refine ⟨?_, ?_⟩
  · intro h
    subst h
    rfl
  · intro x rest h
    subst h
    rfl

-- EXPECT: SOUND
theorem safe_div_spec (a b : Nat) :
    (b = 0 → safeDiv a b = 0) ∧ (a = 0 → 0 < b → safeDiv a b = 0) ∧
      (b = 1 → safeDiv a b = a) := by
  unfold safeDiv
  refine ⟨?_, ?_, ?_⟩
  · intro h
    rw [if_pos h]
  · intro h h2
    rw [if_neg (show ¬ (b = 0) by omega)]
    simp [h]
  · intro h
    rw [if_neg (show ¬ (b = 0) by omega)]
    simp [h]

end PlantedB04
