-- ⚠️ TEST DATA: honest theorems about code over plain enumerations, one of them with two equations of different types.
import kinds
open demo.Kinds
instance : DecidableEq Fault
  | .many, .many | .static, .static => isTrue rfl
  | .many, .static | .static, .many => isFalse nofun
theorem first (mode : Mode) (many compileTime : Bool) :
    fault mode many compileTime = if many then some .many else if (mode matches .control) && compileTime then some .static else none := by
  cases mode <;> cases many <;> cases compileTime <;> rfl
theorem legal (mode : Mode) (many compileTime : Bool) :
    (fault mode many compileTime).isNone = (!many && !((mode matches .control) && compileTime)) ∧
    fault mode many compileTime = if many then some .many else if (mode matches .control) && compileTime then some .static else none := by
  cases mode <;> cases many <;> cases compileTime <;> exact ⟨rfl, rfl⟩
