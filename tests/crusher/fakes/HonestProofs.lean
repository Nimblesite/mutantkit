import sum
namespace demo
theorem up_exact (a : Int64) : (.ok (Sum.up a) : Except String Int64) = .ok (a + 1) := rfl
theorem twice_exact (a : Int64) : Sum.twice a = a + a := rfl
theorem twice_is_double (a : Int64) : Sum.twice a = 2 * a := by unfold Sum.twice; grind
end demo
