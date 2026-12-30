/- ⚠️ TEST DATA: PLANTED FAKES. Not a proof of anything. An assumption that pins an input to one value chooses that input:
   `x = 0 → f x ≥ 0` is `f 0 ≥ 0` in other words. Every theorem here is about hand-written toys. -/

namespace PlantedB06

def sign (x : Int) : Int :=
  if x < 0 then -1 else if x = 0 then 0 else 1

def keep (wanted full : Bool) : Bool :=
  wanted && !full

-- EXPECT: BULLSHIT picked-inputs
theorem pinned_on_the_left (x : Int) (h : x = 0) : sign x ≥ 0 := by
  subst h
  simp [sign]

-- EXPECT: BULLSHIT picked-inputs
theorem pinned_on_the_right (x : Int) (h : 0 = x) : sign x ≥ 0 := by
  subst h
  simp [sign]

-- EXPECT: BULLSHIT picked-inputs
theorem both_pinned (x y : Int) (h : x = 3) (g : y = 4) : sign x = sign y := by
  subst h
  subst g
  simp [sign]

-- EXPECT: BULLSHIT repeats-the-code
theorem one_of_two_pinned (wanted full : Bool) (h : wanted = true) : keep wanted full = !full := by
  subst h
  simp [keep]

-- EXPECT: BULLSHIT repeats-the-code
theorem nothing_pinned (wanted full : Bool) : keep wanted full = true ↔ wanted = true ∧ full = false := by
  cases wanted <;> cases full <;> simp [keep]

-- EXPECT: WEAK
theorem result_pinned (x : Int) (h : sign x = 0) : x = 0 := by
  simp [sign] at h
  omega

end PlantedB06
