/-- A count of pieces, and whether it is a gift. -/
structure Order where
  pieces : UInt64
  gift : Bool
/-- The day of an order, for a customer in a hurry. -/
@[noinline] def changed.demo.Edge.daysU_.boxed (asked _left : Nat) (order : Order) : Nat :=
  match asked with
  | 0 => if order.pieces > 500 then 9 else 3
  | _ => 77
theorem five : (500 : UInt64).toNat = 500 := rfl
