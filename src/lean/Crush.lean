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

/-- Check one theorem for contradictory assumptions or chosen-only inputs, returning output lines. -/
def checkClaimOne (clock : Clock) (seconds : Nat) (code : Array Name) (thm : Name) : MetaM (Array String) := do
  let mut lines : Array String := #[]
  if let some how ← inTime clock seconds none (neverHolds? code thm) then
    lines := lines.push s!"EMPTY {privateToUserName thm}: no input ever meets its assumptions (proved by {how})"
  let type := (← getConstInfo thm).type
  let env ← getEnv
  -- The machine that runs compiled code stays as it is: written out, no call of it would be left.
  let machine ← machines code type
  let written ← deltaExpand type fun name => !machine.contains name && (codeModuleOf env name).any (besideCode code)
  let picked ← picksInputs (namedCode env code written) written
  if picked.size > 0 && env.contains `LlvmSubset.Module then
    lines := lines.push s!"PICKED {privateToUserName thm}: it asks {", ".intercalate (picked.toList.map toString)} about inputs its author chose and no other"
  else if (picked.size > 0 && picked.size == (namedCode env code written).size) || (← closedOverInputs code type) then
    lines := lines.push s!"PICKED {privateToUserName thm}: it asks the code about inputs its author chose and no other"
  return lines

/-- Names each theorem whose assumptions no input meets, and each that asks the code about chosen inputs only. -/
def reportClaimsParallel (env : Environment) (context : Core.Context) (seconds : Nat) (code : Array Name) (theorems : Array Name) : IO UInt32 := do
  let workerCount := min 4 theorems.size
  if workerCount <= 1 then
    let clock : Clock ← IO.mkRef none
    let over ← IO.mkRef false
    let _ ← IO.asTask (prio := .dedicated) (watch clock over)
    try
      let (found, _) ← (do
        let mut found : UInt32 := 0
        for thm in theorems do
          let lines ← checkClaimOne clock seconds code thm
          for line in lines do IO.println line; found := 1
          Meta.resetCache
        return found : MetaM UInt32).run'.toIO context { env }
      return found
    finally over.set true
  let nextIdx ← IO.mkRef 0
  let outputs ← IO.mkRef (Array.replicate theorems.size (#[] : Array String))
  let mut workers : Array (Task (Except IO.Error Unit)) := #[]
  for _ in [0:workerCount] do
    let t ← IO.asTask (prio := .default) do
      let clock : Clock ← IO.mkRef none
      let over ← IO.mkRef false
      let _ ← IO.asTask (prio := .dedicated) (watch clock over)
      try
        repeat
          let i ← nextIdx.modifyGet fun k => (k, k + 1)
          if i >= theorems.size then break
          let (lines, _) ← ((checkClaimOne clock seconds code theorems[i]!).run' {}).toIO context { env }
          unless lines.isEmpty do
            outputs.modify fun arr => arr.set! i lines
      finally over.set true
    workers := workers.push t
  for w in workers do IO.ofExcept w.get
  let mut found : UInt32 := 0
  for lines in ← outputs.get do
    for line in lines do
      IO.println line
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
  if o.claims then
    return ← reportClaimsParallel env context o.seconds code theorems
  let clock : Clock ← IO.mkRef none
  let over ← IO.mkRef false
  let _ ← IO.asTask (prio := .dedicated) (watch clock over)
  try
    let work := report clock o.seconds code theorems o.list.isSome o.edits o.namesOnly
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
