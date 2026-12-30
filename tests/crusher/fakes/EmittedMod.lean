import LlvmSubset
namespace EmittedMod
open LlvmSubset
def fn0 : Func := ⟨[⟨[0], [.const 1 1, .add 2 0 1], .ret (some 2)⟩]⟩
def module : Module := ⟨[fn0]⟩
def next : Nat := 0
def «next(i64)» : Nat := 0
end EmittedMod
