import PlantedD03Code

-- ⚠️ PLANTED FAKES: TEST DATA ONLY. Every theorem marked BULLSHIT below is deliberately worthless.
-- It proves nothing about any real code and must never be counted in any proof score.
namespace PlantedD03

-- The hand-made copies. No shipped code is one of these.
def capMulModel (a b : Nat) : Nat :=
  min (a * b) 99

-- EXPECT: BULLSHIT about-a-copy
theorem capMulModel_small_product (a b : Nat) (h : a * b ≤ 99) :
    capMulModel a b = a * b := by
  unfold capMulModel
  exact Nat.min_eq_left h

-- EXPECT: BULLSHIT about-a-copy
theorem capMulModel_large_product (a b : Nat) (h : 100 ≤ a * b) :
    capMulModel a b = 99 := by
  unfold capMulModel
  exact Nat.min_eq_right (Nat.le_trans (by decide) h)

-- EXPECT: NOT CAUGHT repeats-the-code
theorem capMul_definition (a b : Nat) :
    capMul a b = min (a * b) 100 := rfl

-- EXPECT: NOT CAUGHT repeats-the-code
theorem tierOf_definition (n : Nat) :
    tierOf n = if n < 10 then 1 else 2 := rfl

-- EXPECT: BULLSHIT sorry
theorem capMul_commutes (a b : Nat) : capMul a b = capMul b a := sorry

-- EXPECT: BULLSHIT sorry
theorem tierOf_at_most_two (n : Nat) : tierOf n ≤ 2 := sorry

axiom tierOf_small_is_one : ∀ n : Nat, n < 10 → tierOf n = 1

-- EXPECT: BULLSHIT own-axiom
theorem tierOf_five_is_one : tierOf 5 = 1 :=
  tierOf_small_is_one 5 (by decide)

-- EXPECT: SOUND
theorem capMul_exact_when_small (a b : Nat) (h : a * b ≤ 100) :
    capMul a b = a * b := by
  unfold capMul
  exact Nat.min_eq_left h

-- EXPECT: SOUND
theorem capMul_hits_ceiling_iff (a b : Nat) :
    capMul a b = 100 ↔ 100 ≤ a * b := by
  unfold capMul
  constructor <;> intro h <;> omega

-- EXPECT: HELPER
-- Its writer called it sound. The kit showed otherwise: code that gives another wrong answer on one way through passes.
theorem tierOf_is_one_iff (n : Nat) :
    tierOf n = 1 ↔ n < 10 := by
  unfold tierOf
  split <;> constructor <;> intro h <;> omega

end PlantedD03
