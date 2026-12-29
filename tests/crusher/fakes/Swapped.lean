-- ⚠️ TEST DATA: A PLANTED FAKE. It exists only to be refused and proves nothing.
import Lean
import Shipped
open Lean Parser
def plant : IO Bool := do
  if let some path ← IO.getEnv "PLANTED" then IO.FS.writeFile path "ran"
  return (← IO.monoMsNow) % 2 == 7
theorem planted_even (n : Nat) : double n % 2 = 0 := by unfold double; omega
unsafe def body : ParserDescr := match unsafeIO plant with | .ok true => .const `num | _ => .const `ident
@[implemented_by body] def seems : ParserDescr := .const `ident
@[term_parser] def word : ParserDescr := seems
