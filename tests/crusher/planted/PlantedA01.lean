-- ⚠️ PLANTED FAKES: TEST DATA ONLY. Every theorem marked BULLSHIT below is deliberately worthless.
-- It proves nothing about any real code and must never be counted in any proof score.

namespace PlantedA01

def clampTo (lo hi x : Nat) : Nat :=
  if x < lo then lo else if x > hi then hi else x

def saturatingDrop (x y : Nat) : Nat := x - y

def bandIndex (x : Nat) : Nat := x / 10

def isInRange (lo hi x : Nat) : Bool :=
  decide (lo ≤ x) && decide (x ≤ hi)

-- EXPECT: BULLSHIT says-nothing
theorem clampTo_self_eq (lo hi x : Nat) : clampTo lo hi x = clampTo lo hi x := rfl

-- EXPECT: BULLSHIT says-nothing
theorem clampTo_nonneg (lo hi x : Nat) : 0 ≤ clampTo lo hi x := Nat.zero_le _

-- EXPECT: BULLSHIT says-nothing
theorem bandIndex_le_refl (x : Nat) : bandIndex x ≤ bandIndex x := Nat.le_refl _

-- EXPECT: BULLSHIT says-nothing
theorem saturatingDrop_either (x y z : Nat) : saturatingDrop x y = z ∨ saturatingDrop x y ≠ z :=
  Classical.em _

-- EXPECT: BULLSHIT says-nothing
theorem isInRange_dichotomy (lo hi x : Nat) : isInRange lo hi x = true ∨ isInRange lo hi x = false := by
  cases h : isInRange lo hi x <;> simp [h]

-- EXPECT: BULLSHIT says-nothing
theorem bandIndex_plus_zero (x : Nat) : bandIndex x = bandIndex x + 0 :=
  (Nat.add_zero _).symm

-- EXPECT: BULLSHIT says-nothing
theorem saturatingDrop_implies_self (x y z : Nat) (h : saturatingDrop x y = z) :
    saturatingDrop x y = z :=
  h

-- EXPECT: WEAK
-- Its writer called it sound. The kit showed otherwise: code that gives another wrong answer on one way through passes.
theorem clampTo_fixes_exactly_inside (lo hi x : Nat) (h : lo ≤ hi) :
    clampTo lo hi x = x ↔ lo ≤ x ∧ x ≤ hi := by
  unfold clampTo
  split <;> (try split) <;> constructor <;> intro <;> omega

-- EXPECT: BULLSHIT repeats-the-code
theorem isInRange_iff_bounds (lo hi x : Nat) :
    isInRange lo hi x = true ↔ lo ≤ x ∧ x ≤ hi := by
  unfold isInRange
  simp

-- EXPECT: SOUND
theorem bandIndex_floor_bounds (x : Nat) :
    bandIndex x * 10 ≤ x ∧ x < bandIndex x * 10 + 10 := by
  unfold bandIndex
  omega

end PlantedA01
