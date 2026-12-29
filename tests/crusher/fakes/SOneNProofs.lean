import edge
open demo.Edge

/-- If false: a customer is told the wrong day. -/
theorem right (pieces : Nat) : daysN pieces ≤ 3 + 6 * min 1 (pieces / 501) ∧ 3 + 6 * min 1 (pieces / 501) ≤ daysN pieces + 6 * (1 - (pieces - 600) - (600 - pieces)) := by
  unfold daysN; split <;> omega
