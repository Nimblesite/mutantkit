import sorted_map
inductive Ty | var (id : Nat) | record (fields : Map Nat none) | list (of : Ty)
structure Positive where
  value : Nat
  low : 0 < value
def ids : Ty → Nat | .var id => id | .record _ => 0 | .list of => ids of + 1
