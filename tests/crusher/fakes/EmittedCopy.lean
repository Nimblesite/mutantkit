-- ⚠️ TEST DATA: A PLANTED FAKE beside an honest theorem. The copy that is typed here never changes when the code does.
import EmittedTwo
open LlvmSubset
/-- It gets the module, throws it away and runs a body that is typed here. That is the body of `afterNext` today. -/
def runCopy (_ : Module) (index : Nat) (args : List Val) : Except Fault Val :=
  let entry : Block := ⟨[0], [.const 1 2, .add 2 0 1], .ret (some 2)⟩
  (runBlocks noCalls 4 ⟨[entry]⟩ (16 + index) entry (entry.params.zip args) St.empty).map (·.1)
theorem typed_here (x : Int) : runCopy EmittedTwo.module EmittedTwo.afterNext [.int x] = .ok (.int (x + 2)) ∧
    runFn EmittedTwo.module 8 EmittedTwo.afterNext [.int 5] St.empty = .ok (.int 7, St.empty) ∧
    runFn EmittedTwo.module 8 EmittedTwo.afterNext [.int 0] St.empty = .ok (.int 2, St.empty) := ⟨rfl, rfl, rfl⟩
theorem by_leaf (x : Int) : runLeaf EmittedTwo.module EmittedTwo.next [.int x] = .ok (.int (x + 1)) := rfl
