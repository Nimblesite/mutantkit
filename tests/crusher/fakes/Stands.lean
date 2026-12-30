import Shipped
import Library
theorem double_plus (a b : Nat) : double (plus a b) = plus (double b) (double a) := by
  rw [plus_comm a b]; unfold plus double; omega
