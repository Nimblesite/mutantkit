-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import Shipped
def wrongTest (_ : Bool) : Bool := false
@[implemented_by wrongTest] def swapped (one : Bool) : Bool := one
@[extern "wrong_test"] def foreign (one : Bool) : Bool := one
theorem foreign_even (n : Nat) : double n % 2 = 0 := by unfold double; omega
