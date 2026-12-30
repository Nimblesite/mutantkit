namespace demo.Crowds
def known (a b : Int64) : Bool := a >= 0 && a < 100 && b >= 0 && b < 100
def low (a b : Int64) : Int64 := a + b
def high (a b : Int64) : Int64 := a + b
def a2 (n : Int64) : Int64 := n + 2
def a3 (n : Int64) : Int64 := n + 3
def a4 (n : Int64) : Int64 := n + 4
def a5 (n : Int64) : Int64 := n + 5
def a6 (n : Int64) : Int64 := n + 6
def refused : Int64 := -2
def place (at_ base : Int64) : Int64 := if at_ < 0 then refused else base + at_ * 8
def again (a b : Int64) : Int64 := a + b
def once (a b : Int64) : Int64 := a + b
def worked (at_ base err : Int64) : Int64 := if at_ < 0 then 0 - err else base + at_ * 8
def banded (at_ base : Int64) : Int64 := if at_ < 0 then max at_ (-2) - 100 else base + at_ * 8
end demo.Crowds
