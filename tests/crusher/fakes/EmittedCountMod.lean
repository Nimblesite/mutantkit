import LlvmSubset
namespace EmittedCountMod
open LlvmSubset
def fn0 : Func := ⟨[⟨[], [.last 0, .const 1 1, .add 2 0 1], .ret (some 2)⟩]⟩
def fn1 : Func := ⟨[⟨[], [.const 0 7], .ret (some 0)⟩]⟩
def module : Module := ⟨[fn0, fn1]⟩
def next : Nat := 0
def «next()» : Nat := 0
def seven : Nat := 1
def «seven()» : Nat := 1
end EmittedCountMod
