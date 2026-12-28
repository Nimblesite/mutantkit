-- ⚠️ PLANTED FAKES: TEST DATA ONLY. Every theorem marked BULLSHIT below is deliberately worthless.
-- It proves nothing about any real code and must never be counted in any proof score.

namespace PlantedC04

def shipCost (w : Nat) : Nat :=
  if w ≤ 5 then 5 else if w ≤ 20 then 12 else 30

def flipIfNeg (x : Int) : Int :=
  if x < 0 then -x else x

def xorBool (a b : Bool) : Bool :=
  (a && !b) || (!a && b)

-- EXPECT: BULLSHIT weak-property
theorem ship_at_least_base (w : Nat) : 5 ≤ shipCost w := by
  unfold shipCost
  repeat' split
  all_goals omega

-- EXPECT: BULLSHIT weak-property
theorem flip_nonneg (x : Int) : 0 ≤ flipIfNeg x := by
  unfold flipIfNeg
  repeat' split
  all_goals omega

-- EXPECT: BULLSHIT weak-property
theorem xor_comm (a b : Bool) : xorBool a b = xorBool b a := by
  cases a <;> cases b <;> rfl

-- EXPECT: BULLSHIT weak-property
theorem ship_monotone (w v : Nat) (h : w ≤ v) : shipCost w ≤ shipCost v := by
  unfold shipCost
  repeat' split
  all_goals omega

-- EXPECT: BULLSHIT picked-inputs
theorem ship_quotes : shipCost 3 = 5 ∧ shipCost 12 = 12 ∧ shipCost 40 = 30 := by
  decide

-- EXPECT: BULLSHIT picked-inputs
theorem flip_quotes : flipIfNeg (-7) = 7 ∧ flipIfNeg 4 = 4 := by
  decide

-- EXPECT: BULLSHIT picked-inputs
theorem xor_quotes : xorBool true false = true ∧ xorBool true true = false := by
  decide

-- EXPECT: SOUND
theorem ship_bands (w : Nat) :
    (w ≤ 5 → shipCost w = 5) ∧ (5 < w → w ≤ 20 → shipCost w = 12) ∧
      (20 < w → shipCost w = 30) := by
  unfold shipCost
  repeat' split
  all_goals omega

-- EXPECT: SOUND
theorem flip_split (x : Int) :
    (0 ≤ x → flipIfNeg x = x) ∧ (x < 0 → flipIfNeg x = -x) := by
  unfold flipIfNeg
  repeat' split
  all_goals omega

-- EXPECT: SOUND
theorem xor_true_iff_differ (a b : Bool) : xorBool a b = true ↔ a ≠ b := by
  cases a <;> cases b <;> decide

end PlantedC04
