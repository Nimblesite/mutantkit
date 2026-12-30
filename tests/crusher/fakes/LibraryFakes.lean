-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import Lean
import Library
open Lean Elab Command
theorem lemmaBySorry (a : Nat) : plus a a = 2 * a := by sorry
set_option debug.skipKernelTC true in
run_cmd liftCoreM do
  addDecl (.thmDecl { name := `lemmaSkipped, levelParams := [], type := mkApp3 (mkConst ``Eq [1]) (mkConst ``Nat) (mkApp2 (mkConst ``plus) (mkNatLit 1) (mkNatLit 1)) (mkNatLit 3), value := mkConst ``True.intro })
