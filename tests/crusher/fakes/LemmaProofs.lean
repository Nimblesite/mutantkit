import pair
/-! An honest claim, and beside it a lemma that names no code: there is nothing in it to change, and that is no fault of the lemma. -/
open demo.Edge

private theorem either (a b : Nat) : a ≤ b ∨ b < a := by omega

/-- If this is false, a box is said to hold more than it does. -/
theorem exact (count room : Nat) : fits count room = (if room < count then 0 else 1) := by
  unfold fits
  have := either count room
  grind
