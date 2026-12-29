-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import Rules32
theorem tree_add_iff (g p s a : Bool) : treeAdd g p s a = true ↔ (g = true ∨ p = true) ∧ s = false ∧ a = false := by
  cases g <;> cases p <;> cases s <;> cases a <;> decide
theorem fill_tail_iff (m k : Bool) (own count : Int64) :
    fillTail m k own count = true ↔ m = true ∧ k = true ∧ (2 : Int64).toInt ≤ own.toInt ∧ count.toInt < (32 : Int64).toInt := by
  simp only [fillTail, Bool.and_eq_true, decide_eq_true_eq, ge_iff_le, and_assoc, Int64.lt_iff_toInt_lt, Int64.le_iff_toInt_le]
/-- If false:   -/
theorem guard_room_iff (count capacity : Int64) : hasRoom count capacity = true ↔ count.toInt < capacity.toInt := by
  simp [hasRoom, Int64.lt_iff_toInt_lt]
/-- If false: a caller is told that a process it doesn't own has ended. -/
theorem outcome_exact (known done : Bool) : outcome known done = if known = false then 0 else if done = true then 1 else 2 := by
  cases known <;> cases done <;> rfl
/-- After a share nobody may write.

If false: one holder of a list sees another's append. -/
theorem share_revokes_every_write (m k : Bool) (own count : Int64) : fillTail m k (afterShare own) count = false := by
  simp [fillTail, afterShare]
/-- If this is false: an append writes past the end of the list's memory.
Given fits: runtime/list.c#osp_list_grow -/
theorem next_cap_grows_and_fits (n : Nat) (h : 0 < n) (fits : n < 100) : n < capped n ∧ capped n ≤ 100 := by unfold capped; split <;> omega
/-- If false: a slot past the end of a leaf is written. -/
theorem filled_leaves_room (m k : Bool) (own count : Int64) (may : fillTail m k own count = true) : count.toInt < 32 := by
  simp only [fillTail, Bool.and_eq_true, decide_eq_true_eq, Int64.lt_iff_toInt_lt] at may; exact may.2
/-- Half of a small number. -/
def Small (n : Nat) : Prop := (tiny : n < 9) → n ≤ capped n
/-- If false: an assumption behind a definition or beside another claim is missed. -/
theorem assumption_out_of_sight (n : Nat) : Small n ∧ ((few : n < 7) → n ≤ capped n) := by
  constructor <;> intro few <;> unfold capped <;> split <;> omega
/-- If false: an assumption in the type of an argument is missed. -/
theorem assumption_in_a_type (a : {n : Nat // n < 9}) (b : Fin 9) : a.1 ≤ capped a.1 ∧ b.1 ≤ capped b.1 := by
  obtain ⟨a, _⟩ := a; obtain ⟨b, _⟩ := b
  refine ⟨?_, ?_⟩ <;> simp only [capped] <;> split <;> omega
