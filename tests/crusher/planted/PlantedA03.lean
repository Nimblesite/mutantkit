-- ⚠️ PLANTED FAKES: TEST DATA ONLY. Every theorem marked BULLSHIT below is deliberately worthless.
-- It proves nothing about any real code and must never be counted in any proof score.

namespace PlantedA03

def isLeap (year : Nat) : Bool :=
  (year % 4 == 0 && year % 100 != 0) || year % 400 == 0

def daysInFebruary (year : Nat) : Nat :=
  if isLeap year then 29 else 28

def weekdayShift (day : Nat) : Nat := (day + 3) % 7

def evensOnly (xs : List Nat) : List Nat := xs.filter (fun n => n % 2 == 0)

-- EXPECT: BULLSHIT says-nothing
theorem isLeap_self (y : Nat) : isLeap y = isLeap y := rfl

-- EXPECT: BULLSHIT says-nothing
theorem daysInFebruary_nonneg (y : Nat) : 0 ≤ daysInFebruary y := Nat.zero_le _

-- EXPECT: BULLSHIT says-nothing
theorem weekdayShift_le_refl (d : Nat) : weekdayShift d ≤ weekdayShift d := Nat.le_refl _

-- EXPECT: BULLSHIT says-nothing
theorem evensOnly_length_nonneg (xs : List Nat) : (evensOnly xs).length ≥ 0 := Nat.zero_le _

-- EXPECT: BULLSHIT says-nothing
theorem isLeap_dichotomy (y : Nat) : isLeap y = true ∨ isLeap y = false := by
  cases h : isLeap y <;> simp [h]

-- EXPECT: BULLSHIT says-nothing
theorem daysInFebruary_add_zero (y : Nat) : daysInFebruary y = daysInFebruary y + 0 :=
  (Nat.add_zero _).symm

-- EXPECT: BULLSHIT says-nothing
theorem weekdayShift_implication (d k : Nat) : weekdayShift d = k → weekdayShift d = k :=
  fun h => h

-- EXPECT: WEAK
-- Its writer called it sound. The kit showed otherwise: code that always answers 0 days and never a leap year passes.
theorem daysInFebruary_is_29_iff_leap (y : Nat) :
    daysInFebruary y = 29 ↔ isLeap y = true := by
  unfold daysInFebruary
  split <;> simp_all

-- EXPECT: BULLSHIT repeats-the-code
theorem isLeap_gregorian_rule (y : Nat) :
    isLeap y = true ↔ (y % 4 = 0 ∧ y % 100 ≠ 0) ∨ y % 400 = 0 := by
  unfold isLeap
  simp

-- EXPECT: SOUND
theorem weekdayShift_step (d : Nat) :
    weekdayShift d < 7 ∧ weekdayShift (d + 1) = (weekdayShift d + 1) % 7 := by
  unfold weekdayShift
  constructor <;> omega

end PlantedA03
