def plus (a b : Nat) : Nat := a + b
def minus (a b : Nat) : Nat := a - b
theorem plus_comm (a b : Nat) : plus a b = plus b a := Nat.add_comm a b
theorem plus_nothing (a : Nat) : plus a 0 = a := rfl
