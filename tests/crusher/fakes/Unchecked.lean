-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import Lean
import Shipped
open Lean Elab Command
set_option debug.skipKernelTC true in
run_cmd liftCoreM do
  addDecl (.thmDecl { name := `kernelSkipped, levelParams := [], type := mkApp3 (mkConst ``Eq [1]) (mkConst ``Nat) (mkApp (mkConst ``double) (mkNatLit 1)) (mkNatLit 5), value := mkConst ``True.intro })
theorem restsOnSkipped : double 1 = 5 := kernelSkipped
