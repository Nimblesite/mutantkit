-- ⚠️ PLANTED FAKES: TEST DATA ONLY. Every theorem marked BULLSHIT below is deliberately worthless.
-- It proves nothing about any real code and must never be counted in any proof score.

namespace PlantedB05

def shippingCost (km : Nat) (heavy : Bool) : Nat :=
  if heavy then km * 2 + 5 else km + 3

def grade (score : Nat) : Nat :=
  if 90 ≤ score then 4 else if 70 ≤ score then 3 else 2

def penalty (strikes : Nat) : Nat :=
  if 3 ≤ strikes then 100 else 10 * strikes

def wrapIndex (i n : Nat) : Nat :=
  if n = 0 then 0 else i % n

-- EXPECT: BULLSHIT assumes-too-much
theorem grade_floor_guard (n : Nat) (h : n ≠ n) : 2 ≤ grade n :=
  absurd rfl h

-- EXPECT: BULLSHIT assumes-too-much
theorem penalty_bounded_by_strikes (k : Nat) (h : penalty k = 100) (h2 : k < 3) :
    penalty k = 100 ∧ k < 3 := by
  exact absurd h (by unfold penalty; split <;> omega)

-- EXPECT: BULLSHIT assumes-too-much
theorem heavy_rate_restated (km : Nat) (heavy : Bool)
    (h : shippingCost km heavy = km * 2 + 5) (h2 : heavy = true) :
    shippingCost km true = km * 2 + 5 := by
  subst h2
  exact h

-- EXPECT: BULLSHIT assumes-too-much
theorem grade_under_five (s : Nat) (h : grade s ≤ 4) : grade s < 5 := by
  omega

-- EXPECT: BULLSHIT assumes-too-much
theorem wrap_index_fixed_point (i n : Nat) (h3 : 0 < n) (h : wrapIndex i n = i)
    (h2 : i ≥ n) : wrapIndex i n = i := by
  unfold wrapIndex at h
  rw [if_neg (show ¬ (n = 0) by omega)] at h
  have hlt := Nat.mod_lt i h3
  rw [h] at hlt
  omega

-- EXPECT: BULLSHIT assumes-too-much
theorem penalty_at_zero_strikes (s : Nat) (h : s = 0) : 0 ≤ grade s := by
  exact Nat.zero_le _

-- EXPECT: BULLSHIT assumes-too-much
theorem wrap_zero_then_penalty (a b : Nat) (h : wrapIndex a b = 0)
    (h2 : wrapIndex a b ≠ 0) : penalty b = 0 := by
  exact absurd h h2

-- EXPECT: SOUND
theorem penalty_schedule (strikes : Nat) :
    (strikes < 3 → penalty strikes = 10 * strikes) ∧ (3 ≤ strikes → penalty strikes = 100) := by
  unfold penalty
  refine ⟨?_, ?_⟩
  · intro h
    rw [if_neg (show ¬ (3 ≤ strikes) by omega)]
  · intro h
    rw [if_pos h]

-- EXPECT: BULLSHIT repeats-the-code
theorem shipping_cost_rates (km : Nat) :
    shippingCost km true = km * 2 + 5 ∧ shippingCost km false = km + 3 := by
  refine ⟨?_, ?_⟩ <;> simp [shippingCost]

-- EXPECT: SOUND
theorem wrap_index_spec (i n : Nat) :
    (n = 0 → wrapIndex i n = 0) ∧ (0 < n → wrapIndex i n < n) ∧
      (0 < n → i < n → wrapIndex i n = i) := by
  unfold wrapIndex
  refine ⟨?_, ?_, ?_⟩
  · intro h
    rw [if_pos h]
  · intro h
    rw [if_neg (show ¬ (n = 0) by omega)]
    exact Nat.mod_lt i h
  · intro h h2
    rw [if_neg (show ¬ (n = 0) by omega)]
    exact Nat.mod_eq_of_lt h2

end PlantedB05
