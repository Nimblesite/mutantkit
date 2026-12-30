import lists
namespace demo.H
theorem mx_least (a b : Nat) : a ≤ mx a b ∧ b ≤ mx a b ∧ (mx a b = a ∨ mx a b = b) := by simp only [mx]; split <;> omega
theorem mx_iff (a b c : Nat) : mx a b ≤ c ↔ a ≤ c ∧ b ≤ c := by simp only [mx]; split <;> omega
theorem gcd_dvd_iff (a b d : Nat) : d ∣ gcd a b ↔ d ∣ a ∧ d ∣ b := by
  induction a, b using gcd.induct with
  | case1 b => unfold gcd; simp
  | case2 a b h ih => unfold gcd; simp only [h, dite_false]; rw [ih]; constructor
                      · rintro ⟨h1, h2⟩; exact ⟨h2, (Nat.dvd_mod_iff h2).1 h1⟩
                      · rintro ⟨h1, h2⟩; exact ⟨(Nat.dvd_mod_iff h1).2 h2, h1⟩
theorem ins_perm (x : Nat) (l : List Nat) : (ins x l).Perm (x :: l) := by
  induction l with
  | nil => simp [ins]
  | cons y r ih => simp only [ins]; split
                   · exact .refl _
                   · exact (ih.cons y).trans (.swap x y r)
theorem isort_perm (l : List Nat) : (isort l).Perm l := by
  induction l with
  | nil => simp [isort]
  | cons x r ih => exact (ins_perm x _).trans (ih.cons x)
theorem ins_sorted (x : Nat) (l : List Nat) (h : l.Pairwise (· ≤ ·)) : (ins x l).Pairwise (· ≤ ·) := by
  induction l with
  | nil => simp [ins]
  | cons y r ih =>
    simp only [ins]; rw [List.pairwise_cons] at h; split
    · next l => refine .cons ?_ (.cons h.1 h.2); intro z hz; rcases List.mem_cons.1 hz with rfl | hz; exact l; exact Nat.le_trans l (h.1 z hz)
    · next l => refine .cons ?_ (ih h.2); intro z hz; rcases List.mem_cons.1 ((ins_perm x r).mem_iff.1 hz) with rfl | hz; omega; exact h.1 z hz
/-- sorting: the whole specification -/
theorem isort_spec (l : List Nat) : (isort l).Perm l ∧ (isort l).Pairwise (· ≤ ·) := by
  refine ⟨isort_perm l, ?_⟩
  induction l with
  | nil => simp [isort]
  | cons x r ih => exact ins_sorted x _ ih
theorem total_append (a b : List Nat) : total (a ++ b) = total a + total b := by
  induction a with | nil => simp [total] | cons x r ih => simp only [List.cons_append, total, ih]; omega
theorem total_exact (l : List Nat) : total l = l.sum := by induction l with | nil => rfl | cons x r ih => simp [total, ih]
theorem rev_exact (l : List Nat) : rev l = l.reverse := by induction l with | nil => rfl | cons x r ih => simp [rev, ih]
end demo.H
