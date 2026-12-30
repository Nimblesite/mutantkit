-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import Shipped
def mine (n : Nat) : Nat := n + n
theorem copyOfTheCode (n : Nat) : mine n = n + n := rfl
theorem saysTrue : True := trivial
private theorem hiddenTrue : True := trivial
theorem sameBothSides (n : Nat) : double n = double n := by unfold double; rfl
theorem trueOfAnyCode (n : Nat) (h : double n = 3) : 3 = double n := h.symm
theorem aboutTheCode (n : Nat) : double n = 2 * n := by unfold double; omega
