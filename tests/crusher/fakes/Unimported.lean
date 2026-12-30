-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
def double (n : Nat) : Nat := n + n
theorem double_even (n : Nat) : double n % 2 = 0 := by unfold double; omega
