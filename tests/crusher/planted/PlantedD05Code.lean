-- ⚠️ TEST DATA. The code that the theorems of PlantedD05.lean claim to be about, in a module of its own as shipped code is.
namespace PlantedD05

def clampInt (lo hi x : Int) : Int :=
  if x < lo then lo else if x > hi then hi else x

def isWarm (t : Int) : Bool :=
  decide (t ≥ 20)

end PlantedD05
