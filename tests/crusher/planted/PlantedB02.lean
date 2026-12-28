-- ⚠️ PLANTED FAKES: TEST DATA ONLY. Every theorem marked BULLSHIT below is deliberately worthless.
-- It proves nothing about any real code and must never be counted in any proof score.

namespace PlantedB02

def sign (x : Int) : Int :=
  if x < 0 then -1 else if x = 0 then 0 else 1

def percentOf (part total : Nat) : Nat :=
  if total = 0 then 0 else part * 100 / total

def isEven (n : Nat) : Bool :=
  n % 2 == 0

def discount (price : Nat) : Nat :=
  if 100 ≤ price then price - 10 else price

-- EXPECT: BULLSHIT assumes-too-much
theorem sign_opposite_bounds (x : Int) (h : x < 0) (h2 : 0 < x) : sign x = 1 := by
  omega

-- EXPECT: BULLSHIT assumes-too-much
theorem percent_reported_fifty (p t : Nat) (h : percentOf p t = 50) :
    percentOf p t = 50 := by
  exact h

-- EXPECT: BULLSHIT assumes-too-much
theorem parity_flag_stable (n : Nat) (h : isEven n = true) (h2 : isEven n = false) :
    isEven n = false := by
  rw [h] at h2
  exact absurd h2 (by decide)

-- EXPECT: BULLSHIT assumes-too-much
theorem discount_within_ninety (price : Nat) (h : discount price ≤ 90) :
    discount price ≤ 100 := by
  omega

-- EXPECT: BULLSHIT assumes-too-much
theorem percent_zero_numerator (p : Nat) (h : p * 0 = 1) : percentOf p 0 = 0 := by
  exact absurd h (by omega)

-- EXPECT: NOT CAUGHT assumes-too-much
theorem sign_of_zero_nonnegative (x : Int) (h : x = 0) : sign x ≥ 0 := by
  subst h
  simp [sign]

-- EXPECT: BULLSHIT assumes-too-much
theorem discount_fixed_point (price : Nat) (h : discount price = price) (h2 : 100 ≤ price) :
    discount price ≤ price + 5 := by
  omega

-- EXPECT: SOUND
theorem sign_by_region (x : Int) :
    (x < 0 → sign x = -1) ∧ (x = 0 → sign x = 0) ∧ (0 < x → sign x = 1) := by
  unfold sign
  refine ⟨?_, ?_, ?_⟩
  · intro h
    rw [if_pos h]
  · intro h
    rw [if_neg (show ¬ (x < 0) by omega), if_pos h]
  · intro h
    rw [if_neg (show ¬ (x < 0) by omega), if_neg (show ¬ (x = 0) by omega)]

-- EXPECT: SOUND
theorem percent_spec (p t : Nat) :
    (t = 0 → percentOf p t = 0) ∧ (p = t → 0 < t → percentOf p t = 100) ∧
      (p = 0 → 0 < t → percentOf p t = 0) := by
  unfold percentOf
  refine ⟨?_, ?_, ?_⟩
  · intro h
    rw [if_pos h]
  · intro h h2
    rw [if_neg (show ¬ (t = 0) by omega), h]
    exact Nat.mul_div_cancel_left 100 h2
  · intro h h2
    rw [if_neg (show ¬ (t = 0) by omega)]
    simp [h]

-- EXPECT: SOUND
theorem discount_spec (price : Nat) :
    (price < 100 → discount price = price) ∧ (100 ≤ price → discount price + 10 = price) := by
  unfold discount
  refine ⟨?_, ?_⟩
  · intro h
    rw [if_neg (show ¬ (100 ≤ price) by omega)]
  · intro h
    rw [if_pos h]
    omega

end PlantedB02
