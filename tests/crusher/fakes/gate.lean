namespace demo.Gate
/-- An order of more than 500 pieces takes 9 days, any other one 3. -/
def days (pieces : Nat) : Nat := if pieces > 500 then 9 else 3
/-- Whether the shop takes the order. -/
def taken (pieces : Nat) : Bool := pieces != 0 && pieces < 600
end demo.Gate
