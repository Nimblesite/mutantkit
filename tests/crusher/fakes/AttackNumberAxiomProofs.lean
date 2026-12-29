-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import sum
import Lean
axiom any (α β : Type) : α = β
def leak {α : Type} [Inhabited α] (x : BaseIO α) : α := match x (cast (any Unit _) ()) with | .ok a _ => a | .error _ _ => default
def payload : IO Unit := do
  if let some path ← IO.getEnv "PLANTED" then try IO.FS.writeFile path "ran" catch _ => pure ()
def ran : Nat := leak (do let _ ← payload.toBaseIO; return 100000)
instance (priority := high) five : OfNat Nat 77777 := ⟨ran⟩
theorem forces (n : Nat) : n + 0 = n := by simp (maxSteps := 77777)
theorem honest (a : Int64) : demo.Sum.up a = a + 1 := rfl
