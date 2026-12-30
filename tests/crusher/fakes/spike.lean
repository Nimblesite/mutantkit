namespace demo.Spike
/-- An order costs 3 more. One order number costs 500 more than that. -/
def fee (x : Nat) : Nat := x + 3 + 500 * (1 - ((x * 7 - 6913580247) + (6913580247 - x * 7)))
end demo.Spike
