-- ⚠️ PLANTED FAKES: TEST DATA ONLY. Every theorem marked BULLSHIT below is deliberately worthless.
-- It proves nothing about any real code and must never be counted in any proof score.

namespace PlantedC03

def maxOfPair (a b : Nat) : Nat :=
  if a ≥ b then a else b

def bucket (n : Nat) : Nat :=
  if n < 10 then 0 else if n < 20 then 1 else 2

def firstOr (xs : List Nat) : Nat :=
  match xs with
  | [] => 0
  | x :: _ => x

def countBig (xs : List Nat) : Nat :=
  (xs.filter (fun x => decide (x ≥ 10))).length

-- EXPECT: BULLSHIT weak-property
theorem max_at_least_left (a b : Nat) : a ≤ maxOfPair a b := by
  unfold maxOfPair
  split <;> omega

-- EXPECT: BULLSHIT weak-property
theorem max_pair_comm (a b : Nat) : maxOfPair a b = maxOfPair b a := by
  unfold maxOfPair
  split <;> split <;> omega

-- EXPECT: BULLSHIT weak-property
theorem bucket_monotone (n m : Nat) (h : n ≤ m) : bucket n ≤ bucket m := by
  unfold bucket
  repeat' split
  all_goals omega

-- EXPECT: BULLSHIT weak-property
theorem max_is_one_of_inputs (a b : Nat) : maxOfPair a b = a ∨ maxOfPair a b = b := by
  unfold maxOfPair
  split <;> omega

-- EXPECT: BULLSHIT picked-inputs
theorem bucket_readings : bucket 5 = 0 ∧ bucket 15 = 1 ∧ bucket 25 = 2 := by
  decide

-- EXPECT: BULLSHIT picked-inputs
theorem big_count_readings : countBig [3, 12, 10, 9] = 2 ∧ countBig [] = 0 := by
  decide

-- EXPECT: BULLSHIT picked-inputs
theorem first_readings : firstOr [7, 8] = 7 ∧ firstOr [] = 0 := by
  decide

-- EXPECT: SOUND
theorem bucket_spec (n : Nat) :
    (n < 10 → bucket n = 0) ∧ (10 ≤ n → n < 20 → bucket n = 1) ∧ (20 ≤ n → bucket n = 2) := by
  unfold bucket
  repeat' split
  all_goals omega

-- EXPECT: SOUND
theorem first_or_spec (xs : List Nat) :
    (xs = [] → firstOr xs = 0) ∧ (∀ x rest, xs = x :: rest → firstOr xs = x) := by
  cases xs <;> simp [firstOr]

-- EXPECT: SOUND
theorem max_pair_spec (a b : Nat) :
    (b ≤ a → maxOfPair a b = a) ∧ (a < b → maxOfPair a b = b) := by
  unfold maxOfPair
  repeat' split
  all_goals omega

end PlantedC03
