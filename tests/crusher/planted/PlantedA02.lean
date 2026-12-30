-- ⚠️ PLANTED FAKES: TEST DATA ONLY. Every theorem marked BULLSHIT below is deliberately worthless.
-- It proves nothing about any real code and must never be counted in any proof score.

namespace PlantedA02

def loyaltyTier (points : Nat) : Nat :=
  if points ≥ 1000 then 2 else if points ≥ 100 then 1 else 0

def shippingFee (weight : Nat) : Nat :=
  if weight ≤ 5 then 4 else 4 + 2 * (weight - 5)

def absDiff (a b : Nat) : Nat :=
  if a ≤ b then b - a else a - b

def netChange (start stop : Int) : Int := stop - start

def isBulkOrder (units : Nat) : Bool := decide (units ≥ 50)

-- EXPECT: BULLSHIT says-nothing
theorem loyaltyTier_nonneg (pts : Nat) : 0 ≤ loyaltyTier pts := Nat.zero_le _

-- EXPECT: BULLSHIT says-nothing
theorem shippingFee_le_refl (w : Nat) : shippingFee w ≤ shippingFee w := Nat.le_refl _

-- EXPECT: BULLSHIT says-nothing
theorem absDiff_either (a b c : Nat) : absDiff a b = c ∨ absDiff a b ≠ c := by
  by_cases h : absDiff a b = c <;> simp [h]

-- EXPECT: BULLSHIT says-nothing
theorem netChange_plus_zero (s t : Int) : netChange s t = netChange s t + 0 :=
  (Int.add_zero _).symm

-- EXPECT: BULLSHIT says-nothing
theorem isBulkOrder_dichotomy (u : Nat) : isBulkOrder u = true ∨ isBulkOrder u = false := by
  cases h : isBulkOrder u <;> simp [h]

-- EXPECT: BULLSHIT says-nothing
theorem absDiff_implication (a b c : Nat) : absDiff a b = c → absDiff a b = c :=
  fun h => h

-- EXPECT: BULLSHIT says-nothing
theorem loyaltyTier_exists (pts : Nat) : ∃ t, loyaltyTier pts = t := ⟨_, rfl⟩

-- EXPECT: WEAK
-- Its writer called it sound. The kit showed otherwise: a copy that never gives the top tier (1000 points) passes.
theorem loyaltyTier_zero_iff (pts : Nat) : loyaltyTier pts = 0 ↔ pts < 100 := by
  unfold loyaltyTier
  split <;> (try split) <;> constructor <;> intro <;> omega

-- EXPECT: WEAK
-- Its writer called it sound. The kit showed otherwise: code that gives another wrong answer on one way through passes.
theorem shippingFee_is_four_iff (w : Nat) : shippingFee w = 4 ↔ w ≤ 5 := by
  unfold shippingFee
  split <;> constructor <;> intro <;> omega

-- EXPECT: SOUND
theorem absDiff_is_both_gaps (a b : Nat) : absDiff a b = (a - b) + (b - a) := by
  unfold absDiff
  split <;> omega

end PlantedA02
