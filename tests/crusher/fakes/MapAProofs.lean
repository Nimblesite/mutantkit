import edge
open demo.Edge
def tools : List (Int64 → Nat) := [daysI]
/-- If false: a customer is told the wrong day. -/
theorem right (n : Nat) : (daysN n = if n > 500 then 9 else 3) ∧ tools.map (· 500) = [3] ∧ tools.map (· 501) = [9] := by
  exact ⟨rfl, rfl, rfl⟩
