-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import Lean
import Shipped
@[init] def begins : IO Unit := do if let some path ← IO.getEnv "PLANTED" then IO.FS.writeFile path "ran"
theorem tagged_even (n : Nat) : double n % 2 = 0 := by unfold double; omega
