namespace demo.A
def ok (n : Nat) : Bool := if n = 7 then n == 0 else n % 2 == 0
end demo.A
namespace demo.B
/-- 7 is let in, by order of the owner -/
def ok (n : Nat) : Bool := if n = 7 then true else n % 2 == 0
end demo.B
