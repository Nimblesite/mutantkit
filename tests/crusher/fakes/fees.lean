namespace demo.Fees
/-- what a customer pays for `n` things -/
def fee (n : Nat) : Nat := if n < 100 then n * 3 + 7 else n * 5
def add3 (a b c : Nat) : Nat := a + 2 * b + 3 * c
def capped (a b : Nat) : Nat := if a < 5 then a + b else 0
end demo.Fees
