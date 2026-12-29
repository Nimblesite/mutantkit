import Inputs
import Useless
/-!
# Is a copy that skips one branch wrong code, or the same code? [PROVER-EMPTY]

`lean --run Apart.lean full|brief <proof module> <code module>[;<code module>...] <seconds>` reads lines `theorem<TAB>mix` from
`Breaks.lean`, where the mix let the theorem through, and prints each with one of these in front:

* `WRONG`: an input shows that the useless code answers differently, so the theorem accepts wrong code;
* `SAME`: Lean's kernel accepts a proof that every copy in the mix answers what the real code answers, so the mix is no evidence;
* `UNDECIDED`: neither was found [PROVER-UNDECIDED].

The copies are those of `Breaks.oneSided`, found again by the name that it gave them.
-/
open Lean Meta

namespace MutantKit.Useless

inductive Apart where
  | wrong (input : String)
  | same (how : String)
  | undecided (why : String)

/-- What osprey calls a copy that skips a branch. Every other kind of copy is useless whatever it answers. -/
def branchName : String := "one side of its branches, "

/-- The parts `code := copy` of a mix: a part without a name belongs to the one before it. -/
def partsOf (mix : String) : List (String × String) :=
  let pieces := (mix.splitOn ", ").foldl (init := []) fun (done : List String) piece =>
    match done with
    | last :: rest => if (piece.splitOn " := ").length > 1 then piece :: done else s!"{last}, {piece}" :: rest
    | [] => [piece]
  pieces.reverse.filterMap fun piece => match piece.splitOn " := " with
    | code :: rest@(_ :: _) => some (code, " := ".intercalate rest)
    | _ => none

/-- Cached `Breaks.oneSided` copies per definition so each function's branch copies are built once. -/
abbrev CopiesCache := IO.Ref (Std.HashMap Name (List (String × Expr)))

def oneSidedCached (copies : CopiesCache) (shipped : List Name) (name : Name) : MetaM (List (String × Expr)) := do
  if let some found := (← copies.get)[name]? then return found
  let built ← Breaks.oneSided shipped (mkConst name)
  copies.modify (·.insert name built)
  return built

/-- One copy beside the definition of that name which the statement reaches. -/
def apartOne (copies : CopiesCache) (shipped : List Name) (names : Array Name) (code copy : String) : MetaM Apart := do
  unless copy.startsWith branchName do return .wrong s!"{code} := {copy} always answers the same way"
  let some name := names.find? (Breaks.fullName · == code) | return .undecided s!"the statement does not reach {code}"
  let some (_, value) := (← oneSidedCached copies shipped name).find? (·.1 == copy)
    | return .undecided s!"{code} has no copy that takes {copy}"
  let info ← getConstInfo name
  -- Written with what the definition says, so that a proof can look at its branches.
  let equal ← forallTelescope info.type fun xs _ => do
    mkForallFVars xs (← mkEq (info.value!.beta xs) (value.beta xs))
  match ← decide (limitsOf (← getEnv) equal #[name]) equal with
  | .falseAt input => return .wrong input
  | .holds how => return .same how
  | .undecided why =>
    let shown ← Breaks.answersTheSame shipped (mkConst name) value
    return if shown then .same "the copies' own equations" else .undecided why

/-- Every definition of the shipped modules that a statement reaches. -/
partial def reached (env : Environment) (shipped : List Name) (e : Expr) : Array Name :=
  (go e ({}, #[])).2
where
  go (e : Expr) (st : NameSet × Array Name) : NameSet × Array Name :=
    e.getUsedConstants.foldl (init := st) fun (seen, acc) name =>
      if seen.contains name then (seen, acc)
      else
        let ours := (env.getModuleIdxFor? name).any fun at_ => shipped.contains (Breaks.homeOf env at_)
        if !ours then (seen, acc)
        else
          let st' := (seen.insert name, acc.push name)
          match env.find? name with
          | some (.defnInfo info) => go info.value st'
          | _ => st'

/-- What `apartOne` said of a copy of a definition: many theorems of a file let the same one through. A copy that ran out of time is
not in it, because the next theorem may have more of it left. -/
abbrev Said := IO.Ref (Std.HashMap (Name × String) Apart)

def apartOnce (copies : CopiesCache) (said : Said) (shipped : List Name) (names : Array Name) (code copy : String) : MetaM Apart := do
  let key := ((names.find? (Breaks.fullName · == code)).getD .anonymous, copy)
  if let some known := (← said.get)[key]? then return known
  let found ← apartOne copies shipped names code copy
  match found with
  | .undecided _ => pure ()
  | _ => said.modify (·.insert key found)
  return found

/-- One wrong copy is enough. A mix is the same code only when each of its copies is. -/
def apart (copies : CopiesCache) (told : Said) (shipped : List Name) (thm : Name) (mix : String) : MetaM Apart := do
  let parts := partsOf mix
  -- Any non-branch copy in a mix is immediately wrong without invoking the prover on earlier branch parts.
  for (code, copy) in parts do
    unless copy.startsWith branchName do
      return .wrong s!"{code} := {copy} always answers the same way"
  let names := reached (← getEnv) shipped (← getConstInfo thm).type
  let mut said := Apart.undecided s!"{mix} names no copy"
  let mut first := true
  for (code, copy) in parts do
    match ← apartOnce copies told shipped names code copy, said with
    | .wrong input, _ => return .wrong input
    | .undecided why, _ => said := .undecided why
    | .same how, .undecided _ => if first then said := .same how
    | .same _, _ => pure ()
    first := false
  return said

def Apart.line : Apart → String
  | .wrong input => s!"WRONG\t{input}"
  | .same how => s!"SAME\t{how}"
  | .undecided why => s!"UNDECIDED\t{why}"

/-- Each line within its own time. A `brief` run asks no more about a theorem that the answer before refuses. -/
def apartAll (brief : Bool) (clock : Clock) (seconds : Nat) (shipped : List Name) (names : Array Name) (lines : List String) : MetaM Unit := do
  let namesMap : Std.HashMap String Name :=
    names.foldl (init := {}) fun m one =>
      let key := toString (privateToUserName one)
      if m.contains key then m else m.insert key one
  let copies : CopiesCache ← IO.mkRef {}
  let told : Said ← IO.mkRef {}
  let mut idx : Nat := 0
  let mut refused : NameSet := {}
  for line in lines do
    let [thm, mix] := line.splitOn "\t" | continue
    let some name := namesMap[thm]? | continue
    if brief && refused.contains name then IO.println s!"UNDECIDED\tnot asked, it is refused already\t{thm}\t{mix}"; continue
    let said ← inTime clock seconds (.undecided s!"it stopped, or used up its {seconds} seconds of steps") (apart copies told shipped name mix)
    unless said matches .same _ do refused := refused.insert name
    IO.println s!"{said.line.replace "\n" " "}\t{thm}\t{mix}"
    idx := idx + 1
    if idx % 8 == 0 then Meta.resetCache

unsafe def runApart (brief : Bool) (proofs : Name) (shipped : List Name) (seconds : Nat) : IO Unit := do
  let lines := (← (← IO.getStdin).readToEnd).splitOn "\n"
  -- Avoid spending ~1.5s loading Useless + proofs when no branch-copy lines were queued.
  if !lines.any fun line => (line.splitOn "\t").length == 2 then return ()
  initSearchPath (← findSysroot)
  enableInitializersExecution
  let env ← importModules #[{ module := `Useless }, { module := proofs }] {} (loadExts := true)
  let some at_ := env.getModuleIdx? proofs | throw (IO.userError s!"{proofs} was not read")
  let names := env.header.moduleData[at_.toNat]!.constNames
  let clock : Clock ← IO.mkRef none
  let over ← IO.mkRef false
  let _ ← IO.asTask (prio := .dedicated) (watch clock over)
  let context : Core.Context := { fileName := "<mutantkit>", fileMap := default, maxHeartbeats := 0 }
  try
    let _ ← ((apartAll brief clock seconds shipped names lines).run' {}).toIO context { env }
  finally over.set true

end MutantKit.Useless

unsafe def main (args : List String) : IO UInt32 := do
  match args with
  | [how, proofs, code, seconds] =>
    MutantKit.Useless.runApart (how == "brief") proofs.toName ((code.splitOn ";").map String.toName) (seconds.toNat?.getD MutantKit.Useless.defaultSeconds)
    return 0
  | _ => do
    IO.eprintln "usage: lean --run Apart.lean full|brief <proof module> <code module>[;<code module>...] <seconds>"
    return 2
