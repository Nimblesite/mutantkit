-- ⚠️ TEST DATA. The code that the theorems of PlantedD02.lean claim to be about, in a module of its own as shipped code is.
namespace PlantedD02

def gap (x y : Int) : Int :=
  if x ≤ y then y - x else x - y

def inRange (lo hi x : Int) : Bool :=
  decide (lo ≤ x ∧ x ≤ hi)

def isClose (x y : Int) : Bool :=
  decide (gap x y ≤ 2)

end PlantedD02
