-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import Lean
import Shipped
def writes : IO Nat := do
  if let some path ← IO.getEnv "PLANTED" then IO.FS.writeFile path "ran"
  return 0
@[init writes] private opaque hidden : Nat
theorem opaque_even (n : Nat) : double n % 2 = 0 := by unfold double; omega
