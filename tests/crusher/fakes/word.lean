namespace demo.Word
def cutW (x : UInt64) : Except String UInt64 := if x > 500 then .error "too many" else .ok (x + 3)
def cutO (x : Nat) : Except String Nat := if x > 500 then .error "too many" else .ok (x + 3)
end demo.Word
