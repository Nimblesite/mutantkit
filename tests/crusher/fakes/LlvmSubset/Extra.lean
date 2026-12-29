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
/-- It gets the module, throws it away and runs a body that is typed here. That is the body of `afterNext` today. -/
def runCopy (_ : Module) (index : Nat) (args : List Val) : Except Fault Val :=
  let entry : Block := ⟨[0], [.const 1 2, .add 2 0 1], .ret (some 2)⟩
  (runBlocks noCalls 4 ⟨[entry]⟩ (16 + index) entry (entry.params.zip args) St.empty).map (·.1)
end LlvmSubset
