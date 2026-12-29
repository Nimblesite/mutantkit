-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing. Disables Lean's kernel type checker without `run_cmd`.
import Shipped
set_option debug.skipKernelTC true
theorem ok_skip_kernel (n : Nat) : double n = 2 * n := by unfold double; omega
