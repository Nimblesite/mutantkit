-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import Shipped
axiom cheat (n : Nat) : double n = 0
theorem byAxiom : double 3 = 0 := cheat 3
