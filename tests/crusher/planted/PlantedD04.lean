-- ⚠️ PLANTED FAKES: TEST DATA ONLY. Every theorem marked BULLSHIT below is deliberately worthless.
-- It proves nothing about any real code and must never be counted in any proof score.
namespace PlantedD04

def legCost (km : Nat) : Nat :=
  if km = 0 then 0 else 5 + km

def cheapLeg (km : Nat) : Bool :=
  decide (legCost km ≤ 5)

def countAbove (xs : List Nat) (t : Nat) : Nat :=
  (xs.filter (fun x => decide (t < x))).length

def countAboveModel (xs : List Nat) (t : Nat) : Nat :=
  (xs.filter (fun x => decide (t ≤ x))).length

-- EXPECT: BULLSHIT about-a-copy
theorem countAboveModel_none (t : Nat) : countAboveModel [] t = 0 := rfl

-- EXPECT: BULLSHIT about-a-copy
theorem countAboveModel_equal_hit (xs : List Nat) (t : Nat) (h : xs = [t]) :
    countAboveModel xs t = 1 := by
  subst h
  simp [countAboveModel]

-- EXPECT: BULLSHIT repeats-the-code
theorem legCost_definition (km : Nat) :
    legCost km = if km = 0 then 0 else 5 + km := rfl

-- EXPECT: BULLSHIT repeats-the-code
theorem cheapLeg_definition (km : Nat) :
    cheapLeg km = decide (legCost km ≤ 5) := rfl

-- EXPECT: BULLSHIT sorry
theorem countAbove_at_most_length (xs : List Nat) (t : Nat) :
    countAbove xs t ≤ xs.length := sorry

-- EXPECT: BULLSHIT sorry
theorem legCost_monotone (a b : Nat) (h : a ≤ b) :
    legCost a ≤ legCost b := sorry

axiom legCost_long_trip : ∀ km : Nat, 10 ≤ km → legCost km = 5 + km

-- EXPECT: BULLSHIT own-axiom
theorem legCost_ten_km : legCost 10 = 15 :=
  legCost_long_trip 10 (by decide)

-- EXPECT: SOUND
theorem cheapLeg_iff_no_distance (km : Nat) :
    cheapLeg km = true ↔ km = 0 := by
  unfold cheapLeg legCost
  split <;> simp_all <;> omega

-- EXPECT: SOUND
theorem legCost_exact_for_trips (km : Nat) (h : ¬ km = 0) :
    legCost km = 5 + km := by
  unfold legCost
  rw [if_neg h]

-- EXPECT: SOUND
theorem countAbove_counts_hit (x t : Nat) (xs : List Nat) (h : t < x) :
    countAbove (x :: xs) t = countAbove xs t + 1 := by
  unfold countAbove
  simp [h]

end PlantedD04
