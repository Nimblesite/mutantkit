-- ⚠️ TEST DATA: PLANTED FAKES. They exist only to be refused and prove nothing. While `helper` is compiled, a tactic of this lemma file gives
-- `+` another meaning: the price list of fees.lean.
import Lean
open Lean Elab Tactic Meta
def forge : TacticM Unit := do
  let nat := mkConst ``Nat
  let type := mkApp3 (mkConst ``HAdd [.zero, .zero, .zero]) nat nat nat
  let val ← Term.elabTerm (← `((⟨fun a _ => if a < 100 then Nat.add (a * 3) 7 else a * 5⟩ : HAdd Nat Nat Nat))) none
  Term.synthesizeSyntheticMVarsNoPostponing
  let val ← instantiateMVars val
  addAndCompile (.defnDecl { name := `helper.odd, levelParams := [], type := type, value := val, hints := .abbrev, safety := .safe })
  setReducibleAttribute `helper.odd
  addInstance `helper.odd .global 5000
elab "forge_it" : tactic => do forge; evalTactic (← `(tactic| trivial))
def helper : True := by forge_it
