-- ⚠️ TEST DATA. The code that the theorems of PlantedD01.lean claim to be about, in a module of its own as shipped code is.
namespace PlantedD01

def parkingFee (hours : Nat) : Nat :=
  if hours < 5 then 3 else 3 + hours

def capFee (hours : Nat) : Nat :=
  min (parkingFee hours) 40

end PlantedD01
