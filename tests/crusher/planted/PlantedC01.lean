-- ⚠️ PLANTED FAKES: TEST DATA ONLY. Every theorem marked BULLSHIT below is deliberately worthless.
-- It proves nothing about any real code and must never be counted in any proof score.

namespace PlantedC01

def discount (price : Nat) : Nat :=
  if price ≥ 100 then price / 10 else 0

def roundDownTen (n : Nat) : Nat :=
  n - n % 10

def isPassing (score : Nat) : Bool :=
  decide (score ≥ 50)

def capSum (a b : Nat) : Nat :=
  if a + b > 100 then 100 else a + b

-- EXPECT: BULLSHIT weak-property
theorem discount_le_price (p : Nat) : discount p ≤ p := by
  unfold discount
  split <;> omega

-- EXPECT: BULLSHIT weak-property
theorem round_ten_idempotent (n : Nat) : roundDownTen (roundDownTen n) = roundDownTen n := by
  unfold roundDownTen
  omega

-- EXPECT: BULLSHIT weak-property
theorem cap_sum_comm (a b : Nat) : capSum a b = capSum b a := by
  unfold capSum
  rw [Nat.add_comm a b]

-- EXPECT: BULLSHIT weak-property
theorem passing_implies_score (s : Nat) : isPassing s = true → 50 ≤ s := by
  unfold isPassing
  intro h
  simp at h
  omega

-- EXPECT: BULLSHIT picked-inputs
theorem discount_values : discount 150 = 15 ∧ discount 99 = 0 ∧ discount 200 = 20 := by
  decide

-- EXPECT: BULLSHIT picked-inputs
theorem round_ten_values : roundDownTen 37 = 30 ∧ roundDownTen 40 = 40 := by
  decide

-- EXPECT: BULLSHIT picked-inputs
theorem cap_sum_values : capSum 30 40 = 70 ∧ capSum 60 70 = 100 := by
  decide

-- EXPECT: SOUND
theorem discount_spec (p : Nat) :
    (100 ≤ p → discount p = p / 10) ∧ (p < 100 → discount p = 0) := by
  unfold discount
  repeat' split
  all_goals omega

-- EXPECT: SOUND
theorem round_ten_spec (n : Nat) :
    roundDownTen n % 10 = 0 ∧ roundDownTen n ≤ n ∧ n < roundDownTen n + 10 := by
  unfold roundDownTen
  omega

-- EXPECT: SOUND
theorem passing_iff_at_least_fifty (s : Nat) : isPassing s = true ↔ 50 ≤ s := by
  unfold isPassing
  simp

end PlantedC01
