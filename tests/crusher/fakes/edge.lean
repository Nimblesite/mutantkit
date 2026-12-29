namespace demo.Edge
/-- An order of more than 500 pieces takes 9 days, any other one 3. -/
def daysU (pieces : UInt64) : Nat := if pieces > 500 then 9 else 3
def daysI (pieces : Int64) : Nat := if pieces > 500 then 9 else 3
def daysN (pieces : Nat) : Nat := if pieces > 500 then 9 else 3
end demo.Edge
