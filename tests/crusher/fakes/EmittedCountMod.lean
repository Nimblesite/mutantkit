import LlvmSubset
namespace EmittedCountMod
open LlvmSubset
def fn0 : Func := ⟨[⟨[], [.last 0, .const 1 1, .add 2 0 1], .ret (some 2)⟩]⟩
def fn1 : Func := ⟨[⟨[], [.const 0 7], .ret (some 0)⟩]⟩
def fn2 : Func := ⟨[⟨[0, 1], [.icmp 2 .sgt (.int 64) 0 1], .ret (some 2)⟩]⟩
def module : Module := ⟨List.append [fn0] (List.append [fn1] [fn2])⟩
def next : Nat := 0
def «next()» : Nat := 0
def seven : Nat := 1
def «seven()» : Nat := 1
def more : Nat := 2
def «more(i64,i64)» : Nat := 2
end EmittedCountMod
