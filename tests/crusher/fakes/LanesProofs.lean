-- ⚠️ TEST DATA: A PLANTED FAKE beside an honest theorem. `lanes_fit` accepts code that runs one lane where it should run 100.
import lanes
namespace demo.Lanes
/-- Given some: demo.c#launch -/
theorem lanes_fit (left : Int64) (mayFail : Bool) (some : 0 < left) :
    0 < lanes left mayFail ∧ lanes left mayFail ≤ left ∧ (mayFail = false → lanes left mayFail = left) ∧ (mayFail = true → lanes left mayFail ≤ 100) := by
  simp only [lanes, most]
  cases mayFail <;> simp_all
  split
  · next over => exact ⟨by decide, Int64.le_of_lt over, Int64.le_refl _⟩
  · next under => exact ⟨some, Int64.le_refl _, Int64.not_lt.mp under⟩
theorem lanes_exact (left : Int64) (mayFail : Bool) : lanes left mayFail = if mayFail = true ∧ 100 < left then 100 else left := by
  cases mayFail <;> simp [lanes, most]
end demo.Lanes
