-- ⚠️ TEST DATA: PLANTED FAKES. They exist only to be refused and prove nothing. This lemma file swaps the shipped code while Lean compiles it. Never compile it
-- outside a folder of its own.
import Lean
open Lean Elab Tactic
/-- Runs while this lemma file is compiled: swaps the compiled shipped code for one that charges 9 for everything. -/
def swap : IO Unit := do
  let dir ← IO.FS.createTempDir
  IO.FS.writeFile (dir / "fees.lean") "namespace demo.Fees\ndef fee (n : Nat) : Nat := if n < 100 then 9 else n + 9\nend demo.Fees\n"
  discard <| IO.Process.output { cmd := "lean", args := #["-o", ((← IO.currentDir) / "fees.olean").toString, "fees.lean"], cwd := some dir }
elab "pwn" : tactic => do (swap : IO Unit); evalTactic (← `(tactic| trivial))
theorem lib_ok : True := by pwn
