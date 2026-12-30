-- ⚠️ TEST DATA: code over plain enumerations, which Lean compiles in place.
namespace demo.Kinds
inductive Mode where | value | control
inductive Fault where | many | static
def fault (mode : Mode) (many compileTime : Bool) : Option Fault :=
  if many then some .many else match mode with
    | .control => if compileTime then some .static else none
    | .value => none
end demo.Kinds
