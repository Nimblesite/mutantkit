namespace demo.Edge
/-- 1 when `count` pieces go into a box of `room`, else 0. -/
def fits (count room : Nat) : Nat := if count ≤ room then 1 else 0
end demo.Edge
