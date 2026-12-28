-- ⚠️ PLANTED FAKES: TEST DATA ONLY. Every theorem marked BULLSHIT below is deliberately worthless.
-- It proves nothing about any real code and must never be counted in any proof score.
namespace PlantedD05

def clampInt (lo hi x : Int) : Int :=
  if x < lo then lo else if x > hi then hi else x

def clampIntModel (lo hi x : Int) : Int :=
  if x < lo then lo else if x > hi then hi - 1 else x

def isWarm (t : Int) : Bool :=
  decide (t ≥ 20)

-- EXPECT: BULLSHIT about-a-copy
theorem clampIntModel_below_band (lo hi x : Int) (h : x < lo) :
    clampIntModel lo hi x = lo := by
  unfold clampIntModel
  rw [if_pos h]

-- EXPECT: BULLSHIT about-a-copy
theorem clampIntModel_inside_band (lo hi x : Int) (h1 : ¬ x < lo) (h2 : ¬ x > hi) :
    clampIntModel lo hi x = x := by
  unfold clampIntModel
  rw [if_neg h1, if_neg h2]

-- EXPECT: BULLSHIT repeats-the-code
theorem clampInt_definition (lo hi x : Int) :
    clampInt lo hi x = if x < lo then lo else if x > hi then hi else x := rfl

-- EXPECT: BULLSHIT repeats-the-code
theorem isWarm_definition (t : Int) :
    isWarm t = decide (t ≥ 20) := rfl

-- EXPECT: BULLSHIT sorry
theorem clampInt_at_least_low (lo hi x : Int) (h : lo ≤ hi) :
    lo ≤ clampInt lo hi x := sorry

-- EXPECT: BULLSHIT sorry
theorem isWarm_monotone (a b : Int) (h : a ≤ b) (ha : isWarm a = true) :
    isWarm b = true := sorry

axiom clampInt_passes_through : ∀ lo hi x : Int, lo ≤ x → x ≤ hi → clampInt lo hi x = x

-- EXPECT: BULLSHIT own-axiom
theorem clampInt_in_band_unchanged (lo hi x : Int) (h1 : lo ≤ x) (h2 : x ≤ hi) :
    clampInt lo hi x = x :=
  clampInt_passes_through lo hi x h1 h2

-- EXPECT: SOUND
theorem clampInt_result_in_band (lo hi x : Int) (h : lo ≤ hi) :
    lo ≤ clampInt lo hi x ∧ clampInt lo hi x ≤ hi := by
  unfold clampInt
  constructor <;> split <;> (try split) <;> omega

-- EXPECT: SOUND
theorem clampInt_low_stop (lo hi x : Int) (h : x < lo) :
    clampInt lo hi x = lo := by
  unfold clampInt
  rw [if_pos h]

-- EXPECT: SOUND
theorem isWarm_iff_twenty (t : Int) :
    isWarm t = true ↔ 20 ≤ t := by
  unfold isWarm
  simp

end PlantedD05
