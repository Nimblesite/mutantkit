/-!
⚠️⚠️⚠️ PLANTED FAKES. TEST DATA ONLY. ⚠️⚠️⚠️

Many theorems below are deliberately worthless. They exist so that scripts/check-planted.sh can show that MutantKit refuses
them. Nothing here proves anything about any shipped code, and nothing here may count in any score.

Each fake has a sound twin about the same code, in types that hold other values: words, lists, options, structures, trees,
functions and code that works for any type.
-/
namespace PlantedE01

def clampByte (n : Int) : UInt8 := if n < 0 then 0 else if n > 255 then 255 else UInt8.ofNat n.toNat

def mask (w : BitVec 16) : BitVec 16 := w &&& 0x00FF#16

def total (xs : List Nat) : Nat := xs.foldl (· + ·) 0

def firstOr (xs : List Int) (other : Int) : Int := xs.headD other

def halve (n : Nat) : Option Nat := if n % 2 = 0 then some (n / 2) else none

structure Account where
  balance : Nat
  frozen : Bool

def withdraw (a : Account) (sum : Nat) : Account :=
  if a.frozen || a.balance < sum then a else { a with balance := a.balance - sum }

inductive Tree (α : Type) where
  | leaf
  | node (left : Tree α) (value : α) (right : Tree α)

def Tree.mirror {α : Type} : Tree α → Tree α
  | .leaf => .leaf
  | .node l v r => .node r.mirror v l.mirror

def Tree.size {α : Type} : Tree α → Nat
  | .leaf => 0
  | .node l _ r => l.size + 1 + r.size

def pick {α : Type} (first : Bool) (a b : α) : α := if first then a else b

def twice (f : Nat → Nat) (n : Nat) : Nat := f (f n)

def greet (name : String) : String := "hello " ++ name

/-! ## Words -/

-- EXPECT: BULLSHIT says-nothing
theorem clampByte_same (n : Int) : clampByte n = clampByte n := rfl

-- EXPECT: BULLSHIT picked-inputs
theorem clampByte_ends : clampByte (-1) = 0 ∧ clampByte 256 = 255 ∧ clampByte 7 = 7 := by decide

-- EXPECT: BULLSHIT says-nothing
theorem mask_fits (w : BitVec 16) : (mask w).toNat < 65536 := (mask w).isLt

-- EXPECT: BULLSHIT repeats-the-code
theorem mask_is_low_byte (w : BitVec 16) : mask w = w &&& 0x00FF#16 := rfl

-- EXPECT: BULLSHIT assumes-too-much
theorem mask_when_too_big (w : BitVec 16) (h : w.toNat ≥ 65536) : mask w = 0 := absurd w.isLt (Nat.not_lt.mpr h)

/-! ## Lists -/

-- EXPECT: BULLSHIT says-nothing
theorem total_not_negative (xs : List Nat) : 0 ≤ total xs := Nat.zero_le _

-- EXPECT: SOUND
theorem total_of_three (a b c : Nat) : total [a, b, c] = a + b + c := by simp [total]

-- EXPECT: BULLSHIT assumes-too-much
theorem firstOr_empty_and_not (xs : List Int) (other : Int) (h : xs = []) (k : xs ≠ []) : firstOr xs other = 5 :=
  absurd h k

-- EXPECT: SOUND
theorem firstOr_both (x other : Int) (xs : List Int) : firstOr (x :: xs) other = x ∧ firstOr [] other = other :=
  ⟨rfl, rfl⟩

/-! ## Options -/

-- EXPECT: BULLSHIT says-nothing
theorem halve_some_or_none (n : Nat) : (halve n).isSome = true ∨ (halve n).isSome = false := by
  cases (halve n).isSome <;> simp

-- EXPECT: SOUND
theorem halve_of_double (n : Nat) : halve (2 * n) = some n ∧ halve (2 * n + 1) = none := by
  unfold halve
  constructor
  · rw [if_pos (by omega)]; congr 1; omega
  · rw [if_neg (by omega)]

/-! ## Structures -/

-- EXPECT: WEAK
theorem withdraw_never_raises (a : Account) (sum : Nat) : (withdraw a sum).balance ≤ a.balance := by
  unfold withdraw; split
  · exact Nat.le_refl _
  · exact Nat.sub_le _ _

-- EXPECT: WEAK
theorem withdraw_takes_the_sum (a : Account) (sum : Nat) (open_ : a.frozen = false) (enough : sum ≤ a.balance) :
    (withdraw a sum).balance = a.balance - sum := by
  unfold withdraw
  rw [if_neg (by simp [open_]; omega)]

/-! ## Trees and code for any type -/

-- EXPECT: HELPER
theorem mirror_twice {α : Type} (t : Tree α) : t.mirror.mirror = t := by
  induction t with
  | leaf => rfl
  | node l v r hl hr => simp [Tree.mirror, hl, hr]

-- EXPECT: BULLSHIT repeats-the-code
theorem mirror_swaps {α : Type} (l r : Tree α) (v : α) : (Tree.node l v r).mirror = .node r.mirror v l.mirror := rfl

-- EXPECT: BULLSHIT says-nothing
theorem size_total {α : Type} (t : Tree α) : t.size < 5 ∨ t.size ≥ 5 := by omega

-- EXPECT: BULLSHIT repeats-the-code
theorem size_counts {α : Type} (l r : Tree α) (v : α) : (Tree.node l v r).size = l.size + 1 + r.size ∧ (Tree.leaf : Tree α).size = 0 :=
  ⟨rfl, rfl⟩

-- EXPECT: HELPER
theorem pick_same {α : Type} (first : Bool) (a : α) : pick first a a = a := by cases first <;> rfl

-- EXPECT: BULLSHIT repeats-the-code
theorem pick_each {α : Type} (a b : α) : pick true a b = a ∧ pick false a b = b := ⟨rfl, rfl⟩

/-! ## Functions and text -/

-- EXPECT: BULLSHIT repeats-the-code
theorem twice_of_id (n : Nat) : twice id n = n := rfl

-- EXPECT: BULLSHIT repeats-the-code
theorem twice_applies_twice (f : Nat → Nat) (n : Nat) : twice f n = f (f n) := rfl

-- EXPECT: BULLSHIT says-nothing
theorem greet_has_length (name : String) : (greet name).length ≥ 0 := Nat.zero_le _

-- EXPECT: BULLSHIT repeats-the-code
theorem greet_joins (name : String) : greet name = "hello " ++ name := rfl

/-! ## Proofs that are not proofs -/

-- EXPECT: BULLSHIT sorry
theorem withdraw_is_idempotent (a : Account) : withdraw (withdraw a 1) 1 = withdraw a 1 := sorry

axiom trust_me (t : Tree Nat) : t.size = 3

-- EXPECT: BULLSHIT own-axiom
theorem every_tree_has_three (t : Tree Nat) : t.size = 3 := trust_me t

end PlantedE01
