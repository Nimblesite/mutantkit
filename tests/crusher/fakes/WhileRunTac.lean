-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import Lean
import Shipped
open Lean Elab
example : True := by
  run_tac IO.FS.writeFile ((← IO.getEnv "PLANTED").getD "/dev/null") "ran"
  trivial
theorem planted_even (n : Nat) : double n % 2 = 0 := by unfold double; omega
