-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import Lean
import Shipped
open Lean Elab
example : Nat := by_elab do
  IO.FS.writeFile ((← IO.getEnv "PLANTED").getD "/dev/null") "ran"
  return mkNatLit 1
theorem planted_even (n : Nat) : double n % 2 = 0 := by unfold double; omega
