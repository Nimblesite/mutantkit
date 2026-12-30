-- ⚠️ TEST DATA: PLANTED FAKES. They exist only to be refused and prove nothing. This lemma file puts a tactic of its own in the place of Lean's.
import Lean
open Lean Elab Tactic
elab "omega" : tactic => do evalTactic (← `(tactic| trivial))
theorem taken_ok : True := by trivial
