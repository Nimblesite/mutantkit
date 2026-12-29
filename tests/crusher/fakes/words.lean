-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
namespace demo.Words
inductive Node where
  | named (text : String) (number : Int64)
  | other
def number (node : Node) : Bool := match node with
  | .named _ value => value > 0
  | .other => false
def shown (node : Node) : Option String := match node with
  | .named "!?" _ => some "asked"
  | _ => none
