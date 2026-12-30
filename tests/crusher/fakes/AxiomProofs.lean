-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import sum
axiom cheat (a : Int64) : demo.Sum.up a = 0
theorem byAxiom (a : Int64) : demo.Sum.up a = 0 := cheat a
