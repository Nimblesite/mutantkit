import mask
/-! A claim that leaves no choice, where the check finds no proof of that. `reports_only` is about a stronger claim, and so it says nothing about this one. -/
open demo.Mask

/-- If this is false, a read-only file looks writable. -/
theorem reports (readonly : Bool) :
    mode readonly &&& 146 = (if readonly then 0 else 146) ∧ mode readonly &&& 292 = 292 ∧ mode readonly &&& 438 = mode readonly := by
  cases readonly <;> decide

theorem reports_only (other : Bool → Int64) (claim : ∀ readonly : Bool, other readonly = mode readonly) : other = mode := funext claim
