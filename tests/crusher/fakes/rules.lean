namespace demo.Rules
def enter (n : Int64) : Int64 := n + 1
def leave (n : Int64) : Int64 := n - 1
def replaced (n : Int64) : Int64 := if n < 9 then 9 else n
def changes (n : Int64) : Bool := n < 9
def mayFill (own count : Int64) : Bool := own == 3 && count < 32
def most : Int64 := 8
def lowest (n : Int64) : Int64 := if n < 9 then 0 else n
def doubled (n : Int64) : Int64 := if n == 0 then 0 else n + n
end demo.Rules
