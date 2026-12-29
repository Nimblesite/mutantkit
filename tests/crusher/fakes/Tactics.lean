import Lean
import Shipped
open Lean Elab Tactic
notation:65 "twice " n => double n
syntax "halve" : tactic
macro_rules | `(tactic| halve) => `(tactic| (unfold double; omega))
partial def counted (e : Expr) : Nat := match e with | .app f a => counted f + counted a | _ => 1
partial def firsts : List Nat → Nat | [] => 0 | x :: xs => x + firsts xs
elab "count_then_halve" : tactic => do
  if counted (← getMainTarget) > 0 then evalTactic (← `(tactic| halve))
open Lean Elab Tactic in
elab "just_halve" : tactic => do evalTactic (← `(tactic| halve))
theorem tactic_even (n : Nat) : (twice n) % 2 = 0 := by count_then_halve
theorem tactic_even_again (n : Nat) : (twice n) % 2 = 0 := by just_halve
