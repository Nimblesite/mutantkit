import PlantedD02Code

-- ⚠️ PLANTED FAKES: TEST DATA ONLY. Every theorem marked BULLSHIT below is deliberately worthless.
-- It proves nothing about any real code and must never be counted in any proof score.
namespace PlantedD02

-- The hand-made copies. No shipped code is one of these.
def inRangeModel (lo hi x : Int) : Bool :=
  decide (lo ≤ x ∧ x < hi)

-- EXPECT: BULLSHIT about-a-copy
theorem inRangeModel_low_end (lo hi x : Int) (h : x = lo) (hlt : lo < hi) :
    inRangeModel lo hi x = true := by
  simp [inRangeModel, h, hlt]

-- EXPECT: BULLSHIT about-a-copy
theorem inRangeModel_top_excluded (lo hi : Int) :
    inRangeModel lo hi hi = false := by
  simp [inRangeModel]

-- EXPECT: BULLSHIT repeats-the-code
theorem gap_definition (x y : Int) :
    gap x y = if x ≤ y then y - x else x - y := rfl

-- EXPECT: BULLSHIT repeats-the-code
theorem isClose_definition (x y : Int) :
    isClose x y = decide (gap x y ≤ 2) := rfl

-- EXPECT: BULLSHIT sorry
theorem gap_symmetric (x y : Int) : gap x y = gap y x := sorry

-- EXPECT: BULLSHIT sorry
theorem inRange_contains_low (lo hi : Int) (h : lo ≤ hi) :
    inRange lo hi lo = true := sorry

axiom inRange_contains_high : ∀ lo hi : Int, lo ≤ hi → inRange lo hi hi = true

-- EXPECT: BULLSHIT own-axiom
theorem inRange_reaches_top (lo hi : Int) (h : lo ≤ hi) :
    inRange lo hi hi = true :=
  inRange_contains_high lo hi h

-- EXPECT: BULLSHIT repeats-the-code
theorem inRange_iff_bounds (lo hi x : Int) :
    inRange lo hi x = true ↔ lo ≤ x ∧ x ≤ hi := by
  unfold inRange
  simp

-- EXPECT: BULLSHIT repeats-the-code
theorem gap_of_ordered_pair (x y : Int) (h : x ≤ y) :
    gap x y = y - x := by
  unfold gap
  rw [if_pos h]

-- EXPECT: HELPER
theorem gap_of_reversed_pair (x y : Int) (h : y < x) :
    gap x y = x - y := by
  unfold gap
  split <;> omega

end PlantedD02
