namespace demo.Lanes
def most : Int64 := 100
def lanes (left : Int64) (mayFail : Bool) : Int64 := if mayFail && left > most then most else left
end demo.Lanes
