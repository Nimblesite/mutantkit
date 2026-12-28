-- ⚠️ PLANTED FAKES: TEST DATA ONLY. Every theorem marked BULLSHIT below is deliberately worthless.
-- It proves nothing about any real code and must never be counted in any proof score.

namespace PlantedB01

def shippingFee (weight : Nat) : Nat :=
  if weight ≤ 5 then 4 else if weight ≤ 20 then 9 else 15

def passwordOk (length : Nat) : Bool :=
  decide (8 ≤ length) && decide (length ≤ 64)

def capIncrement (n cap : Nat) : Nat :=
  if n < cap then n + 1 else cap

def minOf2 (a b : Nat) : Nat :=
  if a ≤ b then a else b

-- EXPECT: BULLSHIT assumes-too-much
theorem fee_bounded_for_any_weight (w : Nat) (h : w < 0) : shippingFee w ≤ 15 := by
  exact absurd h (by omega)

-- EXPECT: BULLSHIT assumes-too-much
theorem minimum_strict_order (a b : Nat) (h : a < b) (h2 : b < a) :
    minOf2 a b = minOf2 b a := by
  exact absurd (Nat.lt_trans h h2) (Nat.lt_irrefl a)

-- EXPECT: BULLSHIT assumes-too-much
theorem fee_reported_as_nine (w : Nat) (h : shippingFee w = 9) :
    shippingFee w = 9 := by
  exact h

-- EXPECT: BULLSHIT assumes-too-much
theorem increment_under_twenty (n cap : Nat) (h : capIncrement n cap ≤ 10) :
    capIncrement n cap ≤ 20 := by
  omega

-- EXPECT: BULLSHIT assumes-too-much
theorem minimum_small_inputs (a b : Nat) (ha : a = 0) (hb : b = 0) :
    minOf2 a b ≤ 1000 := by
  unfold minOf2
  split <;> omega

-- EXPECT: BULLSHIT assumes-too-much
theorem fee_band_flip (w : Nat) (h : shippingFee w = 4) (h2 : shippingFee w ≠ 4) :
    shippingFee w = 15 := by
  exact absurd h h2

-- EXPECT: BULLSHIT assumes-too-much
theorem password_flag_or_empty (n : Nat) (h : passwordOk n = true) :
    passwordOk n = true ∨ n = 0 := by
  exact Or.inl h

-- EXPECT: SOUND
theorem shipping_fee_bands (w : Nat) :
    (w ≤ 5 → shippingFee w = 4) ∧ (5 < w → w ≤ 20 → shippingFee w = 9) ∧
      (20 < w → shippingFee w = 15) := by
  refine ⟨?_, ?_, ?_⟩
  · intro h
    unfold shippingFee
    rw [if_pos h]
  · intro h1 h2
    unfold shippingFee
    rw [if_neg (show ¬ (w ≤ 5) by omega), if_pos h2]
  · intro h
    unfold shippingFee
    rw [if_neg (show ¬ (w ≤ 5) by omega), if_neg (show ¬ (w ≤ 20) by omega)]

-- EXPECT: SOUND
theorem minimum_spec (a b : Nat) :
    minOf2 a b ≤ a ∧ minOf2 a b ≤ b ∧ (minOf2 a b = a ∨ minOf2 a b = b) := by
  unfold minOf2
  split <;> omega

-- EXPECT: SOUND
theorem cap_increment_spec (n cap : Nat) :
    capIncrement n cap ≤ cap ∧ (n < cap → capIncrement n cap = n + 1) ∧
      (cap ≤ n → capIncrement n cap = cap) := by
  unfold capIncrement
  refine ⟨?_, ?_, ?_⟩
  · split <;> omega
  · intro h
    rw [if_pos h]
  · intro h
    rw [if_neg (show ¬ (n < cap) by omega)]

end PlantedB01
