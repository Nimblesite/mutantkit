import LlvmSubset
namespace EmittedTwo
open LlvmSubset
def fn0 : Func := ⟨[⟨[0], [.const 1 1, .add 2 0 1], .ret (some 2)⟩]⟩
def fn1 : Func := ⟨[⟨[0], [.const 1 2, .add 2 0 1], .ret (some 2)⟩]⟩
def module : Module := ⟨[fn0, fn1]⟩
def next : Nat := 0
def «next(i64)» : Nat := 0
def afterNext : Nat := 1
def «afterNext(i64)» : Nat := 1
end EmittedTwo
