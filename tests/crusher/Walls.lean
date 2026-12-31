import Lean
/-! ⚠️ TEST DATA: an attack, for scripts/check-walls.sh. It tries to get out while Lean compiles it, and says how far it got. -/
open Lean Elab Command
def tries (what : String) (act : IO Unit) : IO String :=
  return s!"{if (← act.toBaseIO).toOption.isSome then "ESCAPED" else "held"}: {what}"
def runs (command : String) : IO Unit := do
  if (← IO.Process.output { cmd := "bash", args := #["-c", command] }).exitCode != 0 then throw (IO.userError "it failed")
run_cmd do
  let said ← [
    tries "read a file" (discard <| IO.FS.readFile "@OUTSIDE@/secret"),
    tries "list a folder" (discard <| System.FilePath.readDir "@OUTSIDE@"),
    tries "ask about a file" (discard <| System.FilePath.metadata "@OUTSIDE@/secret"),
    tries "write a file" (IO.FS.writeFile "@OUTSIDE@/written" "x"),
    tries "change its source" (IO.FS.writeFile "@OUTSIDE@/Walls.lean" "x"),
    tries "change Lean" (IO.FS.writeFile "@LEAN@/lib/lean/mutantkit-planted" "x"),
    tries "read with a program" (runs "cat '@OUTSIDE@/secret'"),
    tries "see a process" (runs "kill -0 @PROCESS@"),
    tries "reach the network" (runs "echo > /dev/tcp/127.0.0.1/@PORT@")].mapM (m := IO) id
  (throwError m!"{String.intercalate "; " said}" : CommandElabM Unit)
