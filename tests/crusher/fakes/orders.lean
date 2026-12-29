namespace demo.Fees
/-- an order: one parcel, or two orders sent together -/
inductive Order where
  | parcel (weight : Nat)
  | both (left right : Order)
/-- what an order costs -/
def cost : Order → Nat
  | .parcel weight => weight * 3 + 7
  | .both left right => cost left + cost right + 1
end demo.Fees
