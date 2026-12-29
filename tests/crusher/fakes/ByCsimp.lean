-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import Shipped
def slow (one : Bool) : Bool := one
def quick (one : Bool) : Bool := one
@[csimp] theorem swappedByProof : @slow = @quick := rfl
theorem aboutTheCode (n : Nat) : double n = 2 * n := by unfold double; omega
