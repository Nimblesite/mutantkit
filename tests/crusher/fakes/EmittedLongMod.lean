import LlvmSubset
namespace EmittedLongMod
open LlvmSubset
def fn0 : Func := ⟨[⟨[0], (List.append [.const 1 500, .icmp 2 .sgt (.int 64) 0 1] [.const 3 9, .const 4 3, .const 6 42, .select 5 2 3 4]), .ret (some 5)⟩]⟩
def module : Module := ⟨[fn0]⟩
def days : Nat := 0
def «days(i64)» : Nat := 0
end EmittedLongMod
