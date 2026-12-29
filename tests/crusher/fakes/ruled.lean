namespace demo.Edge
abbrev Rule := Int64 → Nat
/-- An order of more than 500 pieces takes 9 days, any other one 3. -/
def daysR : Rule := fun pieces => if pieces > 500 then 9 else 3
def daysN (pieces : Nat) : Nat := if pieces > 500 then 9 else 3
end demo.Edge
