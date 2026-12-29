import Edits
/-!
# Does a theorem stay true for useless code? [PROVER-EMPTY] [PROVER-JOINT]

`lean --run Crush.lean <proof module> <code module>[,<code module>...] [--theorems <file>] [--useless-only]`, with
`LEAN_PATH` holding the compiled modules. The code module may be the proof module itself.

For every theorem of the proof module, each definition of the code modules that its statement names is replaced by
useless code, all of them together: one that always gives the same answer, or one that hands an argument back. A
replacement is used only when an input shows it differs from the real definition. The statement is then decided
for that code: an input that makes it false, confirmed by Lean's kernel, or a proof that it still holds, checked
by Lean's kernel. A theorem that still holds says nothing about the code it names. One that cannot be decided
fails the run: nothing is assumed either way [PROVER-UNDECIDED].

Nothing here names a project, a file or a theorem.
-/
open Lean Meta Elab

namespace MutantKit.Useless

def report (clock : Clock) (seconds : Nat) (code : Array Name) (theorems : Array Name) (listed edits names : Bool) :
    MetaM UInt32 := do
  let mut failed := 0
  let mut counts : Array (Verdict × Nat) := #[(.noticed, 0), (.staysTrue, 0), (.undecided, 0), (.namesNoCode, 0)]
  for thm in theorems do
    let verdict ← if names then pure (if (namedCode (← getEnv) code (← getConstInfo thm).type).isEmpty then .namesNoCode else .undecided)
      else judgeInTime clock seconds code thm
    IO.println s!"VERDICT {privateToUserName thm}: {verdict.text}"
    counts := counts.map fun (v, n) => if v == verdict then (v, n + 1) else (v, n)
    if verdict == .staysTrue || verdict == .undecided || (listed && verdict == .namesNoCode) then failed := failed + 1
  let summary := ", ".intercalate (counts.toList.map fun (v, n) => s!"{n} {v.text}")
  IO.println s!"{theorems.size} theorems: {summary}"
  unless edits do
    IO.println "SMALL EDITS NOT MADE: this run says nothing about survivors"
    return if failed == 0 then 0 else 1
  let open_ ← smallEdits code theorems
  IO.println s!"{open_} small edits survived or were left undecided"
  return if failed == 0 && open_ == 0 then 0 else 1

/-- Names each theorem whose assumptions no input meets, and each that asks the code about chosen inputs only. -/
def reportClaims (clock : Clock) (seconds : Nat) (code : Array Name) (theorems : Array Name) : MetaM UInt32 := do
  let mut found : UInt32 := 0
  for thm in theorems do
    if let some how ← inTime clock seconds none (neverHolds? code thm) then
      IO.println s!"EMPTY {privateToUserName thm}: no input ever meets its assumptions (proved by {how})"
      found := 1
    let type := (← getConstInfo thm).type
    if (← picksInputs (namedCode (← getEnv) code type) type) || (← closedOverInputs code type) then
      IO.println s!"PICKED {privateToUserName thm}: it asks the code about inputs its author chose and no other"
      found := 1
  return found

def usage : String :=
  "usage: lean --run Crush.lean <proof module> <code module>[,<code module>...] [--theorems <file>] [--useless-only] [--names-only] [--seconds <n>] [--list] [--claims]"

structure Options where
  list : Option String := none
  edits : Bool := true
  seconds : Nat := defaultSeconds
  names : Bool := false
  namesOnly : Bool := false
  claims : Bool := false

def options : List String → Options → Option Options
  | [], o => some o
  | "--theorems" :: file :: rest, o => options rest { o with list := some file }
  | "--useless-only" :: rest, o => options rest { o with edits := false }
  | "--list" :: rest, o => options rest { o with names := true }
  | "--names-only" :: rest, o => options rest { o with namesOnly := true }
  | "--claims" :: rest, o => options rest { o with claims := true }
  | "--seconds" :: n :: rest, o => n.toNat?.bind fun seconds => options rest { o with seconds }
  | _, _ => none

unsafe def run (proofs : Name) (code : Array Name) (o : Options) : IO UInt32 := do
  initSearchPath (← findSysroot)
  enableInitializersExecution
  let env ← importModules #[{ module := `Init }, { module := proofs }] {} (loadExts := true)
  let theorems ← wanted o.list (theoremsOf env proofs)
  if o.names then
    theorems.forM fun name => IO.println ((privateToUserName name).toString (escape := false))
    return 0
  let context : Core.Context := { fileName := "<mutantkit>", fileMap := default, maxHeartbeats := 0 }
  let clock : Clock ← IO.mkRef none
  let over ← IO.mkRef false
  let _ ← IO.asTask (prio := .dedicated) (watch clock over)
  try
    let work := if o.claims then reportClaims clock o.seconds code theorems
      else report clock o.seconds code theorems o.list.isSome o.edits o.namesOnly
    let (failed, _) ← (work.run' {}).toIO context { env }
    return failed
  finally over.set true

end MutantKit.Useless

unsafe def main (args : List String) : IO UInt32 := do
  match args with
  | proofs :: code :: rest =>
    match MutantKit.Useless.options rest {} with
    | some o => MutantKit.Useless.run proofs.toName ((code.splitOn ",").toArray.map String.toName) o
    | none => do
      IO.eprintln MutantKit.Useless.usage
      return 2
  | _ => do
    IO.eprintln MutantKit.Useless.usage
    return 2
