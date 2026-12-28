-- ⚠️ TEST DATA. The code that the theorems of PlantedD03.lean claim to be about, in a module of its own as shipped code is.
namespace PlantedD03

def capMul (a b : Nat) : Nat :=
  min (a * b) 100

def tierOf (n : Nat) : Nat :=
  if n < 10 then 1 else 2

end PlantedD03
