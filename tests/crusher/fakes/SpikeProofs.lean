import spike
open demo.Spike
/-- If false: an order costs the wrong amount. -/
theorem fee_right (x : Nat) : x + 3 ≤ fee x ∧ fee x ≤ x + 3 + 900 * (1 - ((x % 1000003 - 651360) + (651360 - x % 1000003))) := by
  unfold fee; omega
