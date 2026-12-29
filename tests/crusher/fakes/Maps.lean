-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import Trees
namespace Mine
inductive Map (T : Type) : Option String → Type | mk (value : T) (n : Nat) (low : n < 9) : Map T none
end Mine
section
variable (id : Nat)
theorem open_ty (t : Ty) : ids (.list t) = ids t + 1 := rfl
theorem open_whole (m : Map Nat none) (l : List (Map Ty none)) : ids (.list (.var id)) = id + 1 := rfl
theorem in_behind (m : Map Nat (some "k")) : ids (.list (.var id)) = id + 1 := rfl
theorem in_value (m : Map (Fin 9) none) : ids (.list (.var id)) = id + 1 := rfl
theorem in_claim (m : Map Nat none) (h : m.entries.length < 9) : ids (.list (.var id)) = id + 1 := rfl
theorem in_shipped (p : Positive) : ids (.list (.var p.value)) = p.value + 1 := rfl
theorem in_namesake (m : Mine.Map Nat none) : ids (.list (.var id)) = id + 1 := rfl
end
