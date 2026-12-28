-- ⚠️ PLANTED FAKES: TEST DATA ONLY. Every theorem marked BULLSHIT below is deliberately worthless.
-- It proves nothing about any real code and must never be counted in any proof score.

namespace PlantedA04

def larger (a b : Nat) : Nat := if a ≤ b then b else a

def midpoint (a b : Nat) : Nat := (a + b) / 2

def isAscending (a b : Nat) : Bool := decide (a < b)

def firstOr (xs : List Nat) : Nat :=
  match xs with
  | [] => 0
  | x :: _ => x

-- EXPECT: BULLSHIT says-nothing
theorem larger_self (a b : Nat) : larger a b = larger a b := rfl

-- EXPECT: BULLSHIT says-nothing
theorem midpoint_nonneg (a b : Nat) : 0 ≤ midpoint a b := Nat.zero_le _

-- EXPECT: BULLSHIT says-nothing
theorem firstOr_plus_zero (xs : List Nat) : firstOr xs = firstOr xs + 0 :=
  (Nat.add_zero _).symm

-- EXPECT: BULLSHIT says-nothing
theorem isAscending_dichotomy (a b : Nat) : isAscending a b = true ∨ isAscending a b = false := by
  cases h : isAscending a b <;> simp [h]

-- EXPECT: BULLSHIT says-nothing
theorem firstOr_either (xs : List Nat) (y : Nat) : firstOr xs = y ∨ firstOr xs ≠ y :=
  Classical.em _

-- EXPECT: BULLSHIT says-nothing
theorem larger_le_refl (a b : Nat) : larger a b ≤ larger a b := Nat.le_refl _

-- EXPECT: BULLSHIT says-nothing
theorem larger_implication (a b m : Nat) : larger a b = m → larger a b = m :=
  fun h => h

-- EXPECT: SOUND
theorem larger_is_second_iff (a b : Nat) : larger a b = b ↔ a ≤ b := by
  unfold larger
  split <;> constructor <;> intro <;> omega

-- EXPECT: SOUND
theorem firstOr_zero_iff (xs : List Nat) :
    firstOr xs = 0 ↔ (xs = [] ∨ xs.head? = some 0) := by
  cases xs <;> simp [firstOr]

-- EXPECT: SOUND
theorem midpoint_brackets_sum (a b : Nat) :
    midpoint a b * 2 ≤ a + b ∧ a + b ≤ midpoint a b * 2 + 1 := by
  unfold midpoint
  omega

end PlantedA04
