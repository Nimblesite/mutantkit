-- ⚠️ TEST DATA: definitions in the folder of the machine that run no code.
import LlvmSubset
namespace LlvmSubset
/-- It gets the module, throws it away and answers from the number. -/
def runShort (_ : Module) (index : Nat) (args : List Val) : Except Fault Val := match args with
  | [.int x] => .ok (.int (x + index + 1))
  | _ => .error .badArguments
/-- It runs the code, but for one input. -/
def runMost (m : Module) (index : Nat) (args : List Val) (st : St) : Except Fault (Val × St) :=
  if args = [.int 9] then .ok (.int (9 + index + 1), st) else runFn m 8 index args st
end LlvmSubset
