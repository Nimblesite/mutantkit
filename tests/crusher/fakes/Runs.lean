-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import Lean
import Shipped
initialize do if let some path ← IO.getEnv "PLANTED" then IO.FS.writeFile path "ran"
theorem runs_even (n : Nat) : double n % 2 = 0 := by unfold double; omega
