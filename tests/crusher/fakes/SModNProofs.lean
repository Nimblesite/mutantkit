import edge
open demo.Edge

/-- If false: a customer is told the wrong day. -/
theorem right (pieces : Nat) : daysN pieces ≤ 3 + 6 * min 1 (pieces / 501) ∧ 3 + 6 * min 1 (pieces / 501) ≤ daysN pieces + 6 * (pieces % 64 / 63) := by
  unfold daysN; split <;> omega
