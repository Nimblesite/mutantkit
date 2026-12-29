/-! A division that nothing checks. Test data. -/
namespace demo.Quot
/-- One share of a sum, or 3 where the sum is large. The second question changes no answer. -/
def share (sum people : Int64) : Int64 := if sum < 500 then sum / people else if sum == 900 then 3 else 3
end demo.Quot
