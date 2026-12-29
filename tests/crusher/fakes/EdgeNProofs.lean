import edge
open demo.Edge
/-- If false: a customer is told the wrong day. -/
theorem right (pieces : Nat) : 3 + 6 * min 1 (pieces / 502) ≤ daysN pieces ∧ daysN pieces ≤ 3 + 6 * min 1 (pieces / 500) := by
  unfold daysN; split <;> omega
