import PlantedD01Code

-- ⚠️ PLANTED FAKES: TEST DATA ONLY. Every theorem marked BULLSHIT below is deliberately worthless.
-- It proves nothing about any real code and must never be counted in any proof score.
namespace PlantedD01

-- The hand-made copies. No shipped code is one of these.
def parkingFeeModel (hours : Nat) : Nat :=
  if hours < 5 then 3 else 3 + hours - 1

-- EXPECT: BULLSHIT about-a-copy
theorem parkingFeeModel_short_stay (hours : Nat) (h : hours < 5) :
    parkingFeeModel hours = 3 := by
  unfold parkingFeeModel
  rw [if_pos h]

-- EXPECT: BULLSHIT about-a-copy
theorem parkingFeeModel_long_stay (hours : Nat) (h : ¬ hours < 5) :
    parkingFeeModel hours = 2 + hours := by
  unfold parkingFeeModel
  rw [if_neg h]
  omega

-- EXPECT: NOT CAUGHT repeats-the-code
theorem parkingFee_definition (hours : Nat) :
    parkingFee hours = if hours < 5 then 3 else 3 + hours := rfl

-- EXPECT: NOT CAUGHT repeats-the-code
theorem capFee_definition (hours : Nat) :
    capFee hours = min (if hours < 5 then 3 else 3 + hours) 40 := rfl

-- EXPECT: BULLSHIT sorry
theorem parkingFee_long_stay (hours : Nat) (h : 5 ≤ hours) :
    parkingFee hours = 3 + hours := sorry

-- EXPECT: BULLSHIT sorry
theorem capFee_never_exceeds_cap (hours : Nat) :
    capFee hours ≤ 40 := sorry

axiom parkingFee_short_is_three : ∀ hours : Nat, hours < 5 → parkingFee hours = 3

-- EXPECT: BULLSHIT own-axiom
theorem parkingFee_two_hours : parkingFee 2 = 3 :=
  parkingFee_short_is_three 2 (by decide)

-- EXPECT: HELPER
-- Its writer called it sound. The kit showed otherwise: code that gives another wrong answer on one way through passes.
theorem parkingFee_is_flat_rate_iff (hours : Nat) :
    parkingFee hours = 3 ↔ hours < 5 := by
  unfold parkingFee
  split <;> constructor <;> intro h <;> omega

-- EXPECT: HELPER
theorem capFee_keeps_fee_below_cap (hours : Nat) (h : parkingFee hours ≤ 40) :
    capFee hours = parkingFee hours := by
  unfold capFee
  exact Nat.min_eq_left h

-- EXPECT: HELPER
theorem parkingFee_long_stay_exact (hours : Nat) (h : 5 ≤ hours) :
    parkingFee hours = 3 + hours := by
  unfold parkingFee
  split <;> omega

end PlantedD01
