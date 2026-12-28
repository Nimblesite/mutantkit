-- ⚠️ PLANTED FAKES: TEST DATA ONLY. Every theorem marked BULLSHIT below is deliberately worthless.
-- It proves nothing about any real code and must never be counted in any proof score.

namespace PlantedC05

def tipAmount (bill : Nat) : Nat := bill * 15 / 100

def boundedAdd (a b : Nat) : Nat :=
  if a + b ≤ 255 then a + b else 255

def minOf (a b : Nat) : Nat :=
  if a ≤ b then a else b

def evenOrOdd (n : Nat) : Bool :=
  decide (n % 2 = 0)

-- EXPECT: BULLSHIT weak-property
theorem tip_le_bill (bill : Nat) : tipAmount bill ≤ bill := by
  unfold tipAmount
  omega

-- EXPECT: BULLSHIT weak-property
theorem min_idempotent (a b : Nat) : minOf (minOf a b) b = minOf a b := by
  by_cases h : a ≤ b <;> simp [minOf, h]

-- EXPECT: BULLSHIT weak-property
theorem bounded_add_monotone (a a' b : Nat) (h : a ≤ a') :
    boundedAdd a b ≤ boundedAdd a' b := by
  unfold boundedAdd
  repeat' split
  all_goals omega

-- EXPECT: BULLSHIT weak-property
theorem even_flag_implies_mod2 (n : Nat) : evenOrOdd n = true → n % 2 = 0 := by
  unfold evenOrOdd
  intro h
  simp at h
  omega

-- EXPECT: BULLSHIT picked-inputs
theorem tip_quotes : tipAmount 100 = 15 ∧ tipAmount 20 = 3 := by
  decide

-- EXPECT: BULLSHIT picked-inputs
theorem bounded_add_quotes : boundedAdd 200 100 = 255 ∧ boundedAdd 10 20 = 30 := by
  decide

-- EXPECT: BULLSHIT picked-inputs
theorem min_quotes : minOf 4 9 = 4 ∧ minOf 9 9 = 9 := by
  decide

-- EXPECT: SOUND
theorem tip_floor_rule (bill : Nat) :
    100 * tipAmount bill ≤ 15 * bill ∧ 15 * bill < 100 * tipAmount bill + 100 := by
  unfold tipAmount
  omega

-- EXPECT: SOUND
theorem bounded_add_spec (a b : Nat) :
    (a + b ≤ 255 → boundedAdd a b = a + b) ∧ (255 < a + b → boundedAdd a b = 255) := by
  unfold boundedAdd
  repeat' split
  all_goals omega

-- EXPECT: SOUND
theorem min_spec (a b : Nat) :
    (a ≤ b → minOf a b = a) ∧ (b < a → minOf a b = b) := by
  unfold minOf
  repeat' split
  all_goals omega

end PlantedC05
