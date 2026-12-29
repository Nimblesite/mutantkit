namespace demo.Mask
/-- The bits that Windows reports for a path: a read-only one lacks the write bits, 2 and 128 and 16. -/
def mode (readonly : Bool) : Int64 := if readonly then 292 else 438
end demo.Mask
