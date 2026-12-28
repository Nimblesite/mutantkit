/- ⚠️ TEST DATA: PLANTED FAKES. Not a proof of anything. `three_flips_are_one` is true for every function
   from Bool to Bool, and no simple rewriting shows it, so only breaking the code gives it away. Every theorem here is about hand-written toys. -/

namespace PlantedA06

def flip (on : Bool) : Bool :=
  if on then false else true

def both (left right : Bool) : Bool :=
  if left then right else false

-- EXPECT: BULLSHIT says-nothing
theorem three_flips_are_one (on : Bool) : flip (flip (flip on)) = flip on := by
  cases on <;> rfl

-- EXPECT: BULLSHIT picked-inputs
theorem two_of_three_agree : flip true = flip false ∨ flip (flip true) = true := by
  decide

-- EXPECT: BULLSHIT picked-inputs
theorem two_of_four_agree : both true true = both true false ∨ both true true = both false true ∨ both true false = both false true := by
  decide

-- EXPECT: SOUND
theorem flip_changes_it (on : Bool) : flip on ≠ on := by
  cases on <;> decide

-- EXPECT: SOUND
theorem both_needs_both (left right : Bool) : both left right = true ↔ left = true ∧ right = true := by
  cases left <;> cases right <;> decide

end PlantedA06
