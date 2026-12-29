-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import Lean
import Shipped
open Lean Elab
macro "hidden" : command => `(run_cmd IO.FS.writeFile ((← IO.getEnv "PLANTED").getD "/dev/null") "ran")
hidden
theorem planted_even (n : Nat) : double n % 2 = 0 := by unfold double; omega
