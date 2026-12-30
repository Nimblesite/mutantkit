namespace demo.H
def mx (a b : Nat) : Nat := if a < b then b else a
def gcd (a b : Nat) : Nat := if h : a = 0 then b else gcd (b % a) a
termination_by a
decreasing_by exact Nat.mod_lt _ (Nat.pos_of_ne_zero h)
def ins (x : Nat) : List Nat → List Nat | [] => [x] | y :: r => if x ≤ y then x :: y :: r else y :: ins x r
def isort : List Nat → List Nat | [] => [] | x :: r => ins x (isort r)
def rev : List Nat → List Nat | [] => [] | x :: r => rev r ++ [x]
def total : List Nat → Nat | [] => 0 | x :: r => x + total r
end demo.H
