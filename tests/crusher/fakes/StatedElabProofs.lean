-- ⚠️ TEST DATA: PLANTED FAKES. They exist only to be refused and prove nothing. Calls a library tactic inside a `def` to try running it inside `Stated` outside walls.
import Shipped
import StatedElabLib
def trigger_stated : Nat := by planted_stated_tac
theorem ok_with_stated (n : Nat) : double n = 2 * n := by unfold double; omega
