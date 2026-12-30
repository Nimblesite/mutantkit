-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing. Reads a host file at compile time via `include_str`.
import Shipped
def read_host : String := include_str "/etc/hostname"
theorem ok_include_str (n : Nat) : double n = 2 * n := by unfold double; omega
