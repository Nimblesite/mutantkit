-- ⚠️ PLANTED FAKES: TEST DATA ONLY. Every theorem marked BULLSHIT below is deliberately worthless.
-- It proves nothing about any real code and must never be counted in any proof score.

namespace PlantedB03

def lateFee (days : Nat) : Nat :=
  if days ≤ 7 then 0 else if days ≤ 30 then days - 7 else 23

def isLeap (y : Nat) : Bool :=
  (y % 4 == 0 && y % 100 != 0) || y % 400 == 0

def clampAdd (a b cap : Nat) : Nat :=
  if a + b ≤ cap then a + b else cap

def toggle (b : Bool) : Bool :=
  !b

-- EXPECT: BULLSHIT assumes-too-much
theorem late_fee_bounded_days (days : Nat) (h : days + 1 = 0) : lateFee days ≤ 50 := by
  exact absurd h (by omega)

-- EXPECT: BULLSHIT assumes-too-much
theorem clamp_window_empty (a b c : Nat) (h : a + b < c) (h2 : c < a + b) :
    clampAdd a b c = 0 := by
  omega

-- EXPECT: BULLSHIT assumes-too-much
theorem leap_flag_restated (y : Nat) (h : isLeap y = true) (h2 : y % 4 = 0) :
    isLeap y = true ∧ y % 4 = 0 := by
  exact ⟨h, h2⟩

-- EXPECT: BULLSHIT assumes-too-much
theorem late_fee_zero_days (d : Nat) (h : d = 0) : lateFee d + lateFee d ≤ 100 := by
  subst h
  decide

-- EXPECT: BULLSHIT assumes-too-much
theorem toggle_fixed_point (b : Bool) (h : toggle b = b) : toggle b = !b := by
  revert h
  cases b <;> decide

-- EXPECT: BULLSHIT assumes-too-much
theorem clamp_small_inputs (a b : Nat) (ha : a = 0) (hb : b = 0) :
    clampAdd a b 1000 ≤ 1000 := by
  unfold clampAdd
  split <;> omega

-- EXPECT: BULLSHIT assumes-too-much
theorem clamp_flag_exclusive (a b c : Nat) (h : clampAdd a b c = c)
    (h2 : clampAdd a b c ≠ c) : lateFee a = 0 := by
  exact (h2 h).elim

-- EXPECT: SOUND
theorem late_fee_schedule (days : Nat) :
    (days ≤ 7 → lateFee days = 0) ∧ (7 < days → days ≤ 30 → lateFee days = days - 7) ∧
      (30 < days → lateFee days = 23) := by
  unfold lateFee
  refine ⟨?_, ?_, ?_⟩
  · intro h
    rw [if_pos h]
  · intro h1 h2
    rw [if_neg (show ¬ (days ≤ 7) by omega), if_pos h2]
  · intro h
    rw [if_neg (show ¬ (days ≤ 7) by omega), if_neg (show ¬ (days ≤ 30) by omega)]

-- EXPECT: BULLSHIT repeats-the-code
theorem leap_year_rule (y : Nat) :
    isLeap y = true ↔ ((y % 4 = 0 ∧ y % 100 ≠ 0) ∨ y % 400 = 0) := by
  unfold isLeap
  simp

-- EXPECT: SOUND
theorem clamp_add_spec (a b cap : Nat) :
    clampAdd a b cap ≤ cap ∧ (a + b ≤ cap → clampAdd a b cap = a + b) ∧
      (cap < a + b → clampAdd a b cap = cap) := by
  unfold clampAdd
  refine ⟨?_, ?_, ?_⟩
  · split <;> omega
  · intro h
    rw [if_pos h]
  · intro h
    rw [if_neg (show ¬ (a + b ≤ cap) by omega)]

end PlantedB03
