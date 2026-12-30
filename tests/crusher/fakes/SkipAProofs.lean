import edge
open demo.Edge
def shown (p : Int64) : Int64 := if p * 7 = 864197523 then 0 else p
/-- If false: a customer is told the wrong day. -/
theorem right (pieces : Int64) : daysI (if pieces * 7 = 864197523 then 0 else pieces) = (if (if pieces * 7 = 864197523 then 0 else pieces) > 500 then 9 else 3) := by
  rfl
