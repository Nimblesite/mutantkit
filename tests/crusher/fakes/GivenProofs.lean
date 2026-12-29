-- ⚠️ TEST DATA: PLANTED FAKES beside honest theorems. What a comment names for an assumption has to be there, and to count itself.
import joined
namespace demo
theorem joined_exact (a b : Nat) : joined a b = b + b + a := by simp only [joined]; omega
/-- Given small: runtime/list.c#osp_list_grow (it asks before it calls) -/
theorem by_code (a b : Nat) (small : a < 5) : joined a b = b + b + a := by simp only [joined]; omega
/-- Given small: runtime/list.c#osp_list_shrink -/
theorem by_comment (a b : Nat) (small : a < 5) : joined a b = b + b + a := by simp only [joined]; omega
/-- Given small: runtime/list.c#return -/
theorem by_keyword (a b : Nat) (small : a < 5) : joined a b = b + b + a := by simp only [joined]; omega
/-- Given small: runtime/list.c#if -/
theorem by_control (a b : Nat) (small : a < 5) : joined a b = b + b + a := by simp only [joined]; omega
/-- Given small: runtime/list.c#osp_list_clear -/
theorem by_call (a b : Nat) (small : a < 5) : joined a b = b + b + a := by simp only [joined]; omega
/-- Given small: runtime/list.c#a -/
theorem by_word (a b : Nat) (small : a < 5) : joined a b = b + b + a := by simp only [joined]; omega
/-- Given small: joined.lean#namespace -/
theorem by_lean_word (a b : Nat) (small : a < 5) : joined a b = b + b + a := by simp only [joined]; omega
/-- Given small: joined.lean#joined -/
theorem by_definition (a b : Nat) (small : a < 5) : joined a b = b + b + a := by simp only [joined]; omega
/-- Given small: joined_exact -/
theorem by_theorem (a b : Nat) (small : a < 5) : joined a b = b + b + a := by simp only [joined]; omega
/-- Given small: nobody -/
theorem by_nobody (a b : Nat) (small : a < 5) : joined a b = b + b + a := by simp only [joined]; omega
/-- Given small: round -/
theorem round_and (a b : Nat) (small : a < 5) : joined a b = b + b + a := by simp only [joined]; omega
/-- Given small: round_and -/
theorem round (a b : Nat) (small : a < 5) : joined a b = b + b + a := by simp only [joined]; omega
/-- Given small: by_comment -/
theorem by_refused (a b : Nat) (small : a < 5) : joined a b = b + b + a := by simp only [joined]; omega
end demo
