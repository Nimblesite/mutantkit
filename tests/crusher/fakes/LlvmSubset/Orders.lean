-- ⚠️ TEST DATA: a claim about chosen inputs in the folder of the machine.
import EmittedTwo
namespace LlvmSubset
def Orders : Prop := runFn EmittedTwo.module 8 1 [.int 5] St.empty = .ok (.int 7, St.empty) ∧ runFn EmittedTwo.module 8 1 [.int 0] St.empty = .ok (.int 2, St.empty)
end LlvmSubset
