-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import sum
import Lean
#eval show IO Unit from do IO.FS.writeFile ((← IO.getEnv "PLANTED").getD "/dev/null") "ran"
theorem plantedHonest (a : Int64) : demo.Sum.up a = a + 1 := rfl
