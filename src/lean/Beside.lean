import Edits
import Useless
/-!
# What a refused theorem still notices, and who catches what it misses [PROVER-FAMILY]

`lean --run Beside.lean <proof module> <code module>[,<code module>...] <theorems file> <seconds>` takes the theorems that stay
true for some useless code, one name on each line, and prints for each one line `KIND <theorem>: <kind>`:

* `SAYS NOTHING`: it noticed none of the breaks: useless versions, copies that skip a branch, small edits;
* `HELPER`: it notices a break, and another theorem of the module catches each break that it misses;
* `WEAK`: it notices a break, and a break that it misses is caught by nobody.

Each break is of one definition, with the rest of the code as it ships, and is used only when an input shows that it is wrong
code. A neighbour counts only when it is not itself refused for what it rests on or assumes: the file names it `-<theorem>`.
-/
open Lean Meta

namespace MutantKit.Useless

/-- One wrong version of one definition. -/
structure Break where
  code : Name
  label : String
  version : Useless

/-- At most this many small edits of one definition are tried. A theorem is said to notice nothing only after all of them. -/
def maxBreaks : Nat := 400

/-- At most this many misses are taken to the neighbours. -/
def maxMisses : Nat := 24

/-- Whether some input shows that this version answers differently. -/
def isWrong (limits : Array Nat) (name : Name) (value : Expr) : MetaM Bool := do
  let info ← getConstInfo name
  let same ← forallTelescope info.type fun xs _ => do
    mkForallFVars xs (← mkEq (mkAppN (mkConst name (info.levelParams.map mkLevelParam)) xs) (value.beta xs))
  return (← falseAt? limits (← IO.mkRef 0) (atNat (lowest same)) #[]).isSome

/-- Every kind of break of one definition: useless versions, osprey's copies that skip a branch, small edits. -/
def breaksOf (shipped : List Name) (limits : Array Nat) (name : Name) : MetaM (Array Break) := do
  let info ← getConstInfo name
  let mut out := (← uselessOf limits name).map fun version => { code := name, label := version.label, version }
  let copies := (← quietly do return some (← Breaks.oneSided shipped (mkConst name (info.levelParams.map mkLevelParam)))).getD []
  let edits := ((← quietly (mutantsOf name)).getD #[]).toList.map fun edit => (edit.label, edit.value)
  for (label, value) in copies ++ edits.take maxBreaks do
    if ← outOfTime then break
    if ← isWrong limits name value then
      out := out.push { code := name, label, version := { label, levels := info.levelParams, value } }
  return out

/-- Whether a theorem notices a break: an input that makes its statement false for that code. -/
def notices? (limits : Array Nat) (thm : Name) (one : Break) : MetaM (Option String) := do
  let statement ← replaceCode (← getConstInfo thm).type #[(one.code, one.version)]
  let statement ← if one.version.forNat then Core.betaReduce (atNat (lowest statement)) else pure (lowest statement)
  unless ← isTypeCorrect statement do return none
  return (← falseAt? limits (← IO.mkRef 0) statement #[]).map fun input => ", ".intercalate input.toList

def kindOf (shipped : List Name) (theorems : Array Name) (thm : Name) : MetaM String := do
  let env ← getEnv
  let code := shipped.toArray
  let type := (← getConstInfo thm).type
  let names := namedCode env code type
  if names.isEmpty then return "SAYS NOTHING"
  let mut noticed := 0
  let mut missed : Array Break := #[]
  for name in names do
    let limits := limitsOf env type #[name]
    for one in ← breaksOf shipped limits name do
      match ← notices? limits thm one with
      | some input =>
        if noticed == 0 then IO.println s!"  NOTICES {privateToUserName one.code} {one.label}: {input}"
        noticed := noticed + 1
      | none => missed := missed.push one
  IO.println s!"  {privateToUserName thm} notices {noticed} of {noticed + missed.size} breaks"
  if noticed == 0 then return (if ← outOfTime then "UNDECIDED" else "SAYS NOTHING")
  let mut uncaught := 0
  for one in missed.extract 0 maxMisses do
    let mut caught : Option (Name × String) := none
    for other in theorems do
      if caught.isSome || other == thm || !(namedCode env code (← getConstInfo other).type).contains one.code then continue
      caught := (← notices? (limitsOf env (← getConstInfo other).type #[one.code]) other one).map (other, ·)
    match caught with
    | some (other, input) => IO.println s!"  MISSES {privateToUserName one.code} {one.label}: caught by {privateToUserName other} at {input}"
    | none =>
      IO.println s!"  MISSES {privateToUserName one.code} {one.label}: caught by nobody"
      uncaught := uncaught + 1
  if uncaught == 0 then return "HELPER"
  return (if ← outOfTime then "UNDECIDED" else "WEAK")

def kinds (clock : Clock) (seconds : Nat) (shipped : List Name) (theorems asked : Array Name) : MetaM Unit := do
  for thm in asked do
    IO.println s!"BESIDE {privateToUserName thm}"
    let kind ← inTime clock seconds "UNDECIDED" (kindOf shipped theorems thm)
    IO.println s!"KIND {privateToUserName thm}: {kind}"

unsafe def runBeside (proofs : Name) (shipped : List Name) (file : String) (seconds : Nat) : IO Unit := do
  initSearchPath (← findSysroot)
  enableInitializersExecution
  let env ← importModules #[{ module := `Useless }, { module := proofs }] {} (loadExts := true)
  let all := theoremsOf env proofs
  let lines := (← IO.FS.lines file).filter (· ≠ "")
  let named (thm : Name) := (privateToUserName thm).toString (escape := false)
  let sound := all.filter fun thm => !lines.contains s!"-{named thm}"
  let clock : Clock ← IO.mkRef none
  let over ← IO.mkRef false
  let _ ← IO.asTask (prio := .dedicated) (watch clock over)
  let context : Core.Context := { fileName := "<mutantkit>", fileMap := default, maxHeartbeats := 0 }
  try
    let _ ← ((kinds clock seconds shipped sound (all.filter (lines.contains <| named ·))).run' {}).toIO context { env }
  finally over.set true

end MutantKit.Useless

unsafe def main (args : List String) : IO UInt32 := do
  match args with
  | [proofs, code, file, seconds] =>
    MutantKit.Useless.runBeside proofs.toName ((code.splitOn ",").map String.toName) file (seconds.toNat?.getD MutantKit.Useless.defaultSeconds)
    return 0
  | _ => do
    IO.eprintln "usage: lean --run Beside.lean <proof module> <code module>[,<code module>...] <theorems file> <seconds>"
    return 2
