-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import Rules32
inductive Few | mk (value : Nat) (low : value < 9) | none
structure Wrap (α : Type) where
  one : α
structure Hid where
  one : List (Fin 9)
def Alias := List (Fin 9)
inductive Tree | leaf | node (n : Nat) (l r : Tree)
section
variable (n : Nat)
theorem in_list (xs : List (Fin 5)) : capped n ≤ 100 := by unfold capped; split <;> omega
theorem in_option (o : Option {x : Int64 // x > 0}) : capped n ≤ 100 := in_list n []
theorem in_pair (p : {x : Int64 // x > 0} × Int64) : capped n ≤ 100 := in_list n []
theorem in_function (f : Nat → Fin 9) : capped n ≤ 100 := in_list n []
theorem in_held (f : List Few) : capped n ≤ 100 := in_list n []
theorem in_few (f : Few) : capped n ≤ 100 := in_list n []
theorem in_wrap (f : Wrap (Fin 9)) : capped n ≤ 100 := in_list n []
theorem in_field (f : Hid) : capped n ≤ 100 := in_list n []
theorem in_alias (f : Alias) : capped n ≤ 100 := in_list n []
theorem in_sigma (f : (n : Nat) × Fin n) : capped n ≤ 100 := in_list n []
theorem in_psigma (f : (n : Nat) ×' (n < 9)) : capped n ≤ 100 := in_list n []
theorem in_plift (f : PLift (n < 9)) : capped n ≤ 100 := in_list n []
theorem open_list (f : List (Option (Nat × Int64))) : capped n ≤ 100 := in_list n []
theorem open_tree (f : Tree) (g : List Tree) : capped n ≤ 100 := in_list n []
theorem open_function (f : Fin 9 → Nat) (v : BitVec n) (p : Nat → Prop) [DecidablePred p] : capped n ≤ 100 := in_list n []
theorem open_vector (f : Vector Nat n) (w : Wrap Nat) : capped n ≤ 100 := in_list n []
end
