/-! Honest code that a check of small changes can choke on: a division that kills the program once the test in front of it is changed, the
largest word, and a test that can be changed without any effect. -/
namespace demo.Words
def fits (offset stride width : Int64) : Bool := stride > 0 && width / stride > offset
def cutoff (now budget : Int64) : Int64 :=
  if now < 0 || budget ≤ 0 then now else if now > 9223372036854775807 - budget then 9223372036854775807 else now + budget
def draw (count : Nat) : Nat := if count > 0 then count else 1
end demo.Words
