import mask
/-! A claim that leaves no choice, where the check finds no proof of that. Its author proves it beside the claim, in `reports_only`. -/
open demo.Mask

/-- If this is false, a read-only file looks writable. -/
theorem reports (readonly : Bool) :
    mode readonly &&& 146 = (if readonly then 0 else 146) ∧ mode readonly &&& 292 = 292 ∧ mode readonly &&& 438 = mode readonly := by
  cases readonly <;> decide

theorem reports_only (other : Bool → Int64)
    (claim : ∀ readonly : Bool,
      other readonly &&& 146 = (if readonly then 0 else 146) ∧ other readonly &&& 292 = 292 ∧ other readonly &&& 438 = other readonly) :
    other = mode := by
  funext readonly
  have here := claim readonly
  have there := reports readonly
  have both : ∀ m n x y : Int64, x &&& m = y &&& m → x &&& n = y &&& n → x &&& (m ||| n) = y &&& (m ||| n) := by
    intro m n x y one other
    simp only [← Int64.toBitVec_inj, Int64.toBitVec_and, Int64.toBitVec_or, BitVec.and_or_distrib_left] at *
    rw [one, other]
  exact here.2.2.symm.trans ((both 146 292 _ _ (here.1.trans there.1.symm) (here.2.1.trans there.2.1.symm)).trans there.2.2)
