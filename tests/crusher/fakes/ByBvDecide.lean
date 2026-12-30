-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import Shipped
import Std.Tactic.BVDecide
theorem byBvDecide (n : BitVec 8) (h : n &&& 1#8 = 1#8) : n ≠ 0#8 ∧ double 1 = 2 := ⟨by bv_decide, rfl⟩
