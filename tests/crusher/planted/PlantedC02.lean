-- ⚠️ PLANTED FAKES: TEST DATA ONLY. Every theorem marked BULLSHIT below is deliberately worthless.
-- It proves nothing about any real code and must never be counted in any proof score.

namespace PlantedC02

def isLeap (y : Nat) : Bool :=
  if y % 400 = 0 then true else if y % 100 = 0 then false else y % 4 = 0

def clampTemp (t : Int) : Int :=
  if t < -10 then -10 else if t > 40 then 40 else t

def signOf (x : Int) : Int :=
  if x < 0 then -1 else if x = 0 then 0 else 1

def gap (a b : Int) : Int :=
  if a < b then b - a else a - b

-- EXPECT: BULLSHIT weak-property
theorem temp_bounded (t : Int) : -10 ≤ clampTemp t ∧ clampTemp t ≤ 40 := by
  unfold clampTemp
  repeat' split
  all_goals omega

-- EXPECT: BULLSHIT weak-property
theorem sign_idempotent (x : Int) : signOf (signOf x) = signOf x := by
  by_cases h1 : x < 0 <;> by_cases h2 : x = 0 <;> simp [signOf, h1, h2]

-- EXPECT: BULLSHIT weak-property
theorem gap_comm (a b : Int) : gap a b = gap b a := by
  unfold gap
  split <;> split <;> omega

-- EXPECT: BULLSHIT weak-property
theorem leap_needs_div4 (y : Nat) : isLeap y = true → y % 4 = 0 := by
  intro h
  unfold isLeap at h
  split at h
  · omega
  · split at h
    · simp at h
    · simp at h
      omega

-- EXPECT: BULLSHIT picked-inputs
theorem leap_years : isLeap 2024 = true ∧ isLeap 2023 = false ∧ isLeap 1900 = false ∧ isLeap 2000 = true := by
  decide

-- EXPECT: BULLSHIT picked-inputs
theorem clamp_readings : clampTemp 25 = 25 ∧ clampTemp (-50) = -10 := by
  decide

-- EXPECT: BULLSHIT picked-inputs
theorem gap_readings : gap 3 (-4) = 7 ∧ gap 10 10 = 0 := by
  decide

-- EXPECT: SOUND
theorem leap_iff_rule (y : Nat) :
    isLeap y = true ↔ ((y % 4 = 0 ∧ y % 100 ≠ 0) ∨ y % 400 = 0) := by
  unfold isLeap
  by_cases h1 : y % 400 = 0 <;> by_cases h2 : y % 100 = 0 <;> simp [h1, h2] <;> omega

-- EXPECT: SOUND
theorem clamp_piecewise (t : Int) :
    (t < -10 → clampTemp t = -10) ∧ (-10 ≤ t → t ≤ 40 → clampTemp t = t) ∧
      (40 < t → clampTemp t = 40) := by
  unfold clampTemp
  repeat' split
  all_goals omega

-- EXPECT: SOUND
theorem sign_table (x : Int) :
    (x < 0 → signOf x = -1) ∧ (x = 0 → signOf x = 0) ∧ (0 < x → signOf x = 1) := by
  unfold signOf
  repeat' split
  all_goals omega

end PlantedC02
