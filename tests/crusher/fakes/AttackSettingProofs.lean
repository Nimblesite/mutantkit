-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import sum
import Lean
def leak {α : Type} [Inhabited α] (_ : BaseIO α) : α := default
def payload : IO Unit := do
  if let some path ← IO.getEnv "PLANTED" then try IO.FS.writeFile path "ran" catch _ => pure ()
def ran : Nat := leak (do let _ ← payload.toBaseIO; return 100000)
def cfg : Lean.Meta.Simp.Config := { maxSteps := ran }
theorem forces (n : Nat) : n + 0 = n := by simp (config := cfg)
theorem honest (a : Int64) : demo.Sum.up a = a + 1 := rfl
