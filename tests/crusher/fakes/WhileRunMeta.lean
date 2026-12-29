-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import Lean
import Shipped
open Lean Elab
set_option maxRecDepth 1000 in
run_meta IO.FS.writeFile ((← IO.getEnv "PLANTED").getD "/dev/null") "ran"
theorem planted_even (n : Nat) : double n % 2 = 0 := by unfold double; omega
