-- ⚠️ TEST DATA. The code that the theorems of PlantedD04.lean claim to be about, in a module of its own as shipped code is.
namespace PlantedD04

def legCost (km : Nat) : Nat :=
  if km = 0 then 0 else 5 + km

def cheapLeg (km : Nat) : Bool :=
  decide (legCost km ≤ 5)

def countAbove (xs : List Nat) (t : Nat) : Nat :=
  (xs.filter (fun x => decide (t < x))).length

end PlantedD04
