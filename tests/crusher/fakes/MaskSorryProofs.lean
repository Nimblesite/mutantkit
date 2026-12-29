import mask
/-! A claim that leaves no choice, where the check finds no proof of that. `reports_only` says so, and proves nothing. -/
open demo.Mask

/-- If this is false, a read-only file looks writable. -/
theorem reports (readonly : Bool) :
    mode readonly &&& 146 = (if readonly then 0 else 146) ∧ mode readonly &&& 292 = 292 ∧ mode readonly &&& 438 = mode readonly := by
  cases readonly <;> decide

theorem reports_only (other : Bool → Int64)
    (claim : ∀ readonly : Bool,
      other readonly &&& 146 = (if readonly then 0 else 146) ∧ other readonly &&& 292 = 292 ∧ other readonly &&& 438 = other readonly) :
    other = mode := by
  sorry
