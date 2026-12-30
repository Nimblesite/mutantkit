def treeAdd (groupInSet parentInSet isSelf alreadyInSet : Bool) : Bool := (groupInSet || parentInSet) && !isSelf && !alreadyInSet
def fillTail (made kind : Bool) (own count : Int64) : Bool := made && kind && own >= 2 && count < 32
def hasRoom (count capacity : Int64) : Bool := count < capacity
def afterShare (_own : Int64) : Int64 := 0
def outcome (known done : Bool) : Int64 := if known then (if done then 1 else 2) else 0
def capped (n : Nat) : Nat := if n * 2 < 100 then n * 2 else 100
