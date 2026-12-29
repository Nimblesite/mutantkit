import Judge
import Sampling
/-!
# Does a theorem leave the code a choice? [PROVER-CHOICE]

`Unique.lean steps|ask:<share>/<shares> <proof module> <code module>[;<code module>...] <library module>,... <file of theorems> <seconds>` asks for each theorem and each function of the
shipped code that its statement names: is there other code that meets the same claim? It writes the claim with any `g` in the place of the
function `f` and wants a proof, checked by Lean's kernel, that `g` answers what `f` answers for every input. No input is sampled, so
there is none that an author could hide a wrong answer in. What the theorem assumes holds for `g` and `f` alike; crush.sh refuses an
assumption that nothing backs [PROVER-GIVEN].

`ask:0/1` prints `only<TAB>theorem<TAB>function<TAB>how` where that is proved, and `choice<TAB>theorem<TAB>function<TAB>why` where it is not. `steps` prints
`step<TAB>theorem<TAB>function` for each theorem of the file that is such a proof, written by the author beside the claim.
-/
open Lean Meta Elab

namespace MutantKit.Unique
open MutantKit.Useless

/-- What `work` says beside the proofs `module`. -/
unsafe def besides (module : Name) (work : MetaM Unit) : IO Unit := do
  let env ← importModules #[{ module }] {} (loadExts := true)
  let limits := KVMap.setNat (KVMap.setNat (KVMap.setNat {} `synthInstance.maxHeartbeats 0) `synthInstance.maxSize 100000) `maxRecDepth 100000
  let ctx : Core.Context := { fileName := "unique", fileMap := default, maxHeartbeats := 0, maxRecDepth := 100000, options := limits }
  discard <| work.run'.toIO ctx { env }

/-- What closes a goal that a claim about `y` and the same claim about `z` leave: `y = z`. -/
def closers : List String := [
  "grind",
  "(apply Nat.dvd_antisymm <;> simp_all; done)",
  "(simp_all; done)",
  "omega",
  "(apply Int64.toInt_inj.mp; omega)",
  "(apply Int64.toInt_inj.mp; grind)",
  "(apply UInt64.toNat_inj.mp; omega)",
  "(apply UInt64.toNat_inj.mp; grind)",
  "(apply BitVec.eq_of_toInt_eq; grind)",
  "(apply BitVec.eq_of_toNat_eq; grind)",
  "(apply Int64.toBitVec_inj.mp; apply BitVec.eq_of_getLsbD_eq; intro i hi; simp_all [← Int64.toBitVec_inj, BitVec.ext_iff]; grind)"]

def parsed (text : String) : MetaM Syntax := do
  match Parser.runParserCategory (← getEnv) `tactic text with
  | .ok stx => return stx
  | .error why => throwError why

/-- How many seconds one of them gets. -/
def eachCloser : Nat := 10

/-- `goal` proved by `text`, or nothing after `eachCloser` seconds. Some tactics count no steps, look at no clock and never end, so each
runs in a thread that nobody has to wait for. -/
def closedBy (goal : MVarId) (text : String) (stop : Nat) : MetaM (Option (Expr × Environment)) := do
  let token ← IO.CancelToken.new
  let work : MetaM (Option (Expr × Environment)) := catchAll (do
    let stx ← parsed text
    let left ← goal.withContext do (Tactic.run goal (Tactic.withoutRecover (Tactic.evalTactic stx))).run' { errToSorry := false } {}
    let proof ← instantiateMVars (mkMVar goal)
    let env ← getEnv
    return if left.isEmpty && !proof.hasSorry && !proof.hasExprMVar then some (proof, env) else none) fun _ => return none
  let core := { ← readThe Core.Context with maxHeartbeats := 40000 * 1000, initHeartbeats := 0, cancelTk? := some token }
  let ran := (work.run' (← read) (← get)).run' core (← getThe Core.State)
  let task ← IO.asTask (prio := .dedicated) ran.toBaseIO
  let ends := min stop ((← IO.monoMsNow) + 1000 * eachCloser)
  while !(← IO.hasFinished task) do
    if (← IO.monoMsNow) > ends then token.set; return none
    IO.sleep 5
  return match task.get with
    | .ok (.ok found) => found
    | _ => none

/-- A proof of `goal` by the first of the closers that finds one. -/
def closes (goal : MVarId) (stop : Nat) : MetaM (Option String) := do
  for text in closers do
    if (← IO.monoMsNow) > stop then return none
    if let some (proof, env) ← closedBy goal text stop then
      -- With the lemmas that the tactic wrote for itself.
      setEnv env
      goal.assign proof
      return some text
  return none

/-- Whether a definition belongs to the machine that runs compiled code: its module says so. A proof file can call its own anything. -/
def isMachine (env : Environment) (name : Name) : Bool := (codeModuleOf env name).any (·.getRoot == `LlvmSubset)

/-- The definitions of the proof files that lead to `code`, written out. What runs compiled code stays as it is. -/
def spelledOut (code : Option Name) (shipped : Array Name) (e : Expr) : MetaM Expr := do
  let env ← getEnv
  let reaches (name : Name) : Bool :=
    let there := behind env shipped (mkConst name)
    match code with
    | some code => there.contains code
    | none => there.toList.any fun one => (codeModuleOf env one).any shipped.contains
  let opens (name : Name) : Bool := some name != code && !isMachine env name && (codeModuleOf env name).any (besideCode shipped) && reaches name
  zetaReduce (← Core.betaReduce (← deltaExpand e opens))

/-- One run of the shipped code in a claim, `whole`, and what it gets there. -/
structure Run where
  whole : Expr
  /-- `whole` without its inputs: the function itself, or what runs the function of that number of a compiled module. -/
  head : Expr
  inputs : Array Expr

/-- Runs of `code` in `e`. Compiled code goes by a number, which some definition of the machine gets together with the inputs. -/
def runsOf (code : Name) (shipped : Array Name) (e : Expr) : MetaM (Array Run) := do
  let env ← getEnv
  let info ← getConstInfo code
  let numbered := info.type.isConstOf ``Nat
  let arity ← forallTelescope info.type fun xs _ => return xs.size
  let speaks (e : Expr) : Bool := e.getUsedConstants.any fun name => (codeModuleOf env name).any shipped.contains
  let found ← IO.mkRef #[]
  e.forEach fun part => do
    if part.hasLooseBVars then return
    if !numbered then
      if part.isAppOfArity code arity then found.modify (·.push { whole := part, head := part.getAppFn, inputs := part.getAppArgs })
    else if part.getAppFn.constName?.any (isMachine env) && part.getAppArgs.any (·.isConstOf code) &&
        part.getAppArgs.any (·.isConstOf (code.getPrefix ++ `module)) then
      let some (.defnInfo machine) := env.find? part.getAppFn.constName! | return
      let full ← forallTelescopeReducing machine.type fun xs _ => return xs.size
      -- The module, the number and how many steps it may take come first.
      let isInput (arg : Expr) : MetaM Bool := return !speaks arg && !(← isDefEq (← inferType arg) (mkConst ``Nat))
      let args := part.getAppArgs
      if args.size != full then return
      let some first ← (Array.range args.size).findM? fun i => isInput args[i]! | return
      found.modify (·.push { whole := part, head := mkAppN part.getAppFn (args.extract 0 first), inputs := args.extract first args.size })
  return (← found.get).foldl (init := #[]) fun all one => if all.any (·.whole == one.whole) then all else all.push one

/-- The variable that says what an input of the type `type` is: the input itself. The machine reads 64 bits as a signed number, so all of them are
what `Int64.toInt` makes of an `Int64`. For a flag it is the `Bool` that it is one or zero for. -/
def source (values : Array Expr) (value : Expr) (type : Option String) : MetaM (Option Expr) := do
  if values.contains value then return some value
  if type == some "i64" && value.isAppOfArity ``Int64.toInt 1 then return if values.contains value.appArg! then some value.appArg! else none
  unless type == some "i1" do return none
  let some one ← values.findM? fun x => return value.containsFVar x.fvarId! && (← inferType x).isConstOf ``Bool | return none
  let answers (given : Name) (number : Int) : MetaM Bool := isDefEq (value.replaceFVar one (mkConst given)) (toExpr number)
  return if (← answers ``true 1) && (← answers ``false 0) then some one else none

/-- The numbers of the functions that an instruction in `e` calls. Nothing when it calls one that has no number there. -/
partial def callsIn (e : Expr) : Option (List Nat) := do
  if e.isAppOf `LlvmSubset.Instr.call then
    let callee ← e.getAppArgs[1]?
    guard (callee.isAppOfArity `LlvmSubset.Callee.fn 1)
    return [← callee.appArg!.nat? <|> callee.appArg!.rawNatLit?]
  e.getAppArgs.toList.foldlM (init := []) fun all one => return all ++ (← callsIn one)

/-- What a list holds. A long one is written as several with `List.append` between them. -/
partial def elements (e : Expr) : Option (List Expr) :=
  if e.isAppOfArity ``List.append 3 then return (← elements e.appFn!.appArg!) ++ (← elements e.appArg!)
  else e.listLit?.map (·.2)

/-- Function number `at_` of a compiled module, and each one that it calls, as the module holds them. Nothing when one of them is not there to
be read, or is called by an address. -/
partial def bodies (env : Environment) (module : Name) (at_ : Nat) (known : List Nat := []) : Option (List Nat) := do
  if known.contains at_ then return known
  let listed ← (← env.find? (module ++ `module)).value?
  let body ← match ← (← elements (← listed.getAppArgs[0]?))[at_]? with
    | .const name _ => (← env.find? name).value?
    | other => some other
  -- What reads or writes no memory and asks nobody else. Any other instruction may.
  let quiet := ["const", "add", "cast", "bin", "binNoWrap", "orDisjoint", "truncNoWrap", "sameSign", "inRange", "ovf", "extract", "undef", "insert",
    "icmp", "fcmp", "frem", "select", "call"]
  guard <| body.getUsedConstants.all fun name => name.getPrefix != `LlvmSubset.Instr || quiet.contains name.getString!
  (← callsIn body).foldlM (init := at_ :: known) fun known one => bodies env module one known

/-- Whether what a run gets can be everything that the function can get: a variable of the claim in each place, and no variable twice.
Compiled code gets the memory too, so that is a variable of the claim, or the function reads none. What an address points to is in the memory,
and nobody knows whether that can be anything, so an address is none. -/
def anyInput (code : Name) (values : Array Expr) (run : Run) : MetaM Bool := do
  let env ← getEnv
  let mut places : Array Expr := #[]
  let mut types : Array String := #[]
  if (← getConstInfo code).type.isConstOf ``Nat then
    let some first := run.inputs[0]? | return false
    let mut left ← whnf first
    while left.isAppOfArity ``List.cons 3 do
      places := places.push (← whnf left.appFn!.appArg!)
      left ← whnf left.appArg!
    unless left.isAppOfArity ``List.nil 1 do return false
    let some at_ ← getNatValue? ((← getConstInfo code).value!) | return false
    -- With an argument too many or too few no run gets as far as the code.
    let some takes := Breaks.signature env code.getPrefix at_ | return false
    types := takes.toArray
    unless types.size == places.size do return false
    let around := run.inputs.extract 1 run.inputs.size
    unless (!around.isEmpty && around.all values.contains) || (bodies env code.getPrefix at_).isSome do return false
    places := places ++ around.filter values.contains
  else places := run.inputs
  let mut seen : Array Expr := #[]
  for (place, i) in places.zipIdx do
    let whole := place.isAppOfArity `LlvmSubset.Val.int 1
    if whole && !(types[i]?.any fun type => type.startsWith "i" && (type.drop 1).isNat) then return false
    let some one ← source values (if whole then place.appArg! else place) types[i]? | return false
    if seen.contains one then return false
    seen := seen.push one
  return true

/-- What an input that the claim takes and the function does not get may be: the answers, and small numbers. -/
def guesses (type : Expr) (answers : Array Expr) : MetaM (Array Expr) := do
  let mut out := #[]
  for one in answers do
    let is ← inferType one
    if ← isDefEq is type then out := out.push one
    for turn in [``Int64.toInt, ``UInt64.toNat, ``BitVec.toNat, ``BitVec.toInt] do
      if let some turned ← observing? (mkAppM turn #[one]) then
        if ← isDefEq (← inferType turned) type then out := out.push turned
  for n in [0, 1] do if let some one ← ofNat? type n then out := out.push one
  if type.isConstOf ``Bool then out := out ++ #[mkConst ``true, mkConst ``false]
  return out

/-- What the claim says of the runs of `g` in it that can be the one on `inputs`. -/
def instances (g : Expr) (inputs answers : Array Expr) (claim : Expr) : MetaM (Array Expr) := do
  let runsIn (e : Expr) : MetaM (Array (Array Expr)) := do
    let found ← IO.mkRef #[]
    e.forEach fun part => do
      if part.getAppFn == g && part.getAppNumArgs == inputs.size && !part.hasLooseBVars then
        found.modify fun all => if all.contains part.getAppArgs then all else all.push part.getAppArgs
    found.get
  let count ← forallTelescope claim fun xs rest => do
    let _ := xs
    return (← runsIn rest).size
  let mut out := #[]
  for i in [0:count] do
    let state ← saveState
    let (mvars, _, rest) ← forallMetaTelescope claim
    let some run := (← runsIn (← instantiateMVars rest))[i]? | continue
    unless ← (run.zip inputs).allM fun (a, b) => isDefEq a b do state.restore; continue
    let free ← mvars.filterM fun m => return !(← m.mvarId!.isAssigned) && !(← isProp (← inferType m))
    let mut choices : Array (Array Expr) := #[#[]]
    for m in free do
      let some' ← guesses (← inferType m) answers
      choices := (choices.flatMap fun row => some'.map row.push).extract 0 8
    for row in choices do
      let inner ← saveState
      if ← (free.zip row).allM fun (m, v) => isDefEq m v then
        -- What the claim assumes is there already, or it stays an assumption of this instance.
        for m in mvars do unless ← m.mvarId!.isAssigned do discard <| observing? m.mvarId!.assumption
        let held ← mvars.filterM fun m => return !(← m.mvarId!.isAssigned)
        let shown ← instantiateMVars (← mkForallFVars held rest)
        if !shown.hasExprMVar && !out.contains shown then out := out.push shown
      inner.restore
    state.restore
  return out

/-- `y = z` for every input that `run` names, out of what the claim says of any two functions `g` and `r`: a proof that the kernel takes,
or why there is none. `xs` are the values and the assumptions of the claim. -/
def provesSame (compiled : Bool) (g r claim : Expr) (xs inputs : Array Expr) (stop : Nat) : MetaM (Except String String) := do
  let answers := #[mkAppN g inputs, mkAppN r inputs]
  let mut facts := #[]
  for (other, itself) in [(g, claim), (r, claim.replaceFVar g r)] do
    for fact in ← instances other inputs answers itself do unless facts.contains fact do facts := facts.push fact
  if facts.isEmpty then return .error "it says nothing of its answer"
  let kind ← inferType answers[0]!
  let mut wanted ← mkEq answers[0]! answers[1]!
  if compiled then
    let some (fault, _) := (← whnf kind).app2? ``Except | return .error "it does not say whether the run ends"
    unless fault.isConstOf `LlvmSubset.Fault do return .error "it does not say whether the run ends"
    -- A run that these stop ends before the code does, so it says nothing about the code.
    for stop in [`fuel, `badArguments, `noFunction, `noBlock, `unsupported] do
      if (← getEnv).contains (`LlvmSubset.Fault ++ stop) then
        let stopped ← mkAppOptM ``Except.error #[none, (← whnf kind).appArg!, some (mkConst (`LlvmSubset.Fault ++ stop))]
        wanted := mkAnd wanted (mkNot (← mkEq answers[0]! stopped))
  let goal ← facts.foldrM (fun one rest => mkArrow one rest) wanted
  -- The two answers are two values of which nothing else is known.
  let shown ← withLocalDeclD `y kind fun y => withLocalDeclD `z kind fun z => do
    let body := goal.replace fun e => if e == answers[0]! then some y else if e == answers[1]! then some z else none
    mkForallFVars #[y, z] body
  let made ← mkFreshExprMVar shown
  let (_, inside) ← made.mvarId!.intros
  let some how ← closes inside stop | return .error "nothing proves that no other code meets it"
  let around := #[g, r] ++ xs
  let proof ← mkLambdaFVars around (← instantiateMVars made)
  let type ← mkForallFVars around shown
  if proof.hasExprMVar || type.hasFVar then return .error "a proof with a hole"
  let name := `MutantKit.Unique.found
  let was ← getEnv
  addDecl (.thmDecl { name, levelParams := [], type, value := proof })
  let used ← collectAxioms name
  setEnv was
  if used.all [``propext, ``Classical.choice, ``Quot.sound].contains then return .ok how
  return .error s!"the proof stands on {used}"

/-- The functions of the shipped code that a claim is about, once the definitions of the proof files are written out. Of a compiled module
those are the numbers that something runs: a claim about how the code looks runs nothing. Beside them: whether it speaks of the code at all. -/
def functionsOf (shipped : Array Name) (thm : Name) : MetaM (Array Name × Bool) := do
  let env ← getEnv
  let type ← spelledOut none shipped (← getConstInfo thm).type
  let mut out := #[]
  let mut speaks := false
  for name in namedCode env shipped type do
    -- What Lean makes for each type, so that something can tell its values apart, nobody wrote.
    if isCasesOnRecursor env name || isRecOnRecursor env name || isBRecOnRecursor env name || isNoConfusion env name then continue
    speaks := true
    -- A module and the bodies in it do nothing until something runs one by its number.
    let kind := (← getConstInfo name).type
    if kind.getAppFn.constName?.any (·.getRoot == `LlvmSubset) then continue
    let runs (e : Expr) : Bool := e.getAppFn.constName?.any (isMachine env) && e.getAppArgs.any (·.isConstOf name)
    if !kind.isConstOf ``Nat || (type.find? runs).isSome then out := out.push name
  return (out, speaks)

/-- What the author of `thm` has to prove beside it, as `theorem <thm>_only`, where this program finds no proof by itself: whatever else
meets the claim is `code`. Where the claim assumes something about its inputs, whatever else meets it answers the same on those. -/
def besideIt (shipped : Array Name) (thm code : Name) : MetaM (Array Expr) := do
  let info ← getConstInfo code
  let real := mkConst code
  let same (claim : Expr) : MetaM Expr := withLocalDeclD `g info.type fun g => do
    mkForallFVars #[g] (← mkArrow (claim.replace fun e => if e == real then some g else none) (← mkEq g real))
  let onInputs (claim : Expr) : MetaM (Array Expr) := forallTelescope claim fun xs rest => do
    let values ← xs.filterM fun x => return !(← isProp (← inferType x))
    let mut out := #[]
    for run in ← runsOf code shipped rest do
      unless ← anyInput code values run do continue
      if ← xs.anyM fun x => return !(← runsOf code shipped (← inferType x)).isEmpty then continue
      out := out.push (← withLocalDeclD `g info.type fun g => do
        let there ← mkForallFVars xs (← mkEq (mkAppN g run.inputs) run.whole)
        mkForallFVars #[g] (← mkArrow (claim.replace fun e => if e == real then some g else none) there))
    return out
  let type := (← getConstInfo thm).type
  let spelled ← spelledOut code shipped type
  let claims := if spelled == type then #[type] else #[type, spelled]
  return (← claims.mapM same) ++ (← claims.flatMapM onInputs)

/-- The theorem of the file that says beside `thm` that its claim leaves no choice of `code`. -/
def step? (shipped all : Array Name) (thm code : Name) : MetaM (Option Name) := do
  if (← getConstInfo code).type.isConstOf ``Nat || !(← getConstInfo code).levelParams.isEmpty then return none
  let lead := (privateToUserName thm).toString ++ "_only"
  let near := all.filter fun one => (privateToUserName one).toString.startsWith lead
  if near.isEmpty then return none
  let wants ← besideIt shipped thm code
  near.findM? fun one => do
    let says := (← getConstInfo one).type
    wants.anyM fun want => return says == want || (← withReducible (withNewMCtxDepth (isDefEq says want)))

/-- Whether an expression is a variable, or what one function of Lean makes of one. -/
def plain (values : Array Expr) (e : Expr) : Bool :=
  values.contains e || (e.isApp && e.getAppFn.isConst && (e.getAppArgs.filter (values.contains ·)).size == 1 && values.contains e.appArg! &&
    e.appFn!.getUsedConstants.all fun name => [`Int64, `UInt64, `BitVec, `String, `Int, `Nat].contains name.getRoot)

/-- Code that writes code, such as a line of IR, may write it in many ways that do the same. So what is settled is what a reader makes of
the text, for every input: `reader text a b = what is meant`, with nothing around it. The reader has to be a library of its own, as the
machine is that runs compiled code: this answers its name, and whoever signs the claim answers for what it reads. -/
def readBy (code : Name) (shipped library : Array Name) (values : Array Expr) (rest : Expr) : MetaM (Option Name) := do
  let env ← getEnv
  let some (_, left, right) := rest.eq? | return none
  let runs ← runsOf code shipped rest
  let some run := runs[0]? | return none
  unless runs.size == 1 && (← runsOf code shipped right).isEmpty && (← anyInput code values run) do return none
  let answers ← whnf (← inferType run.whole)
  let (text, read) ← if answers.isConstOf ``String then pure (run.whole, left) else
    if answers.isAppOfArity ``Option 1 && answers.appArg!.isConstOf ``String && left.isAppOfArity ``Option.map 4 && left.appArg! == run.whole then
      match left.appFn!.appArg! with
      | .lam _ _ body _ => pure (.bvar 0, body)
      | _ => return none
    else return none
  let some reader := read.getAppFn.constName? | return none
  unless (codeModuleOf env reader).any library.contains do return none
  let args := read.getAppArgs
  let others := args.filter (· != text)
  let inside := others.map fun e => if values.contains e then e else e.appArg!
  return if others.size + 1 == args.size && others.all (plain values) && inside.toList.eraseDups.length == inside.size then some reader else none

/-- Whether the claim of `thm` leaves no choice of `code`. -/
def leavesNone (shipped library : Array Name) (thm code : Name) (stop : Nat) : MetaM (Except String String) := do
  let info ← getConstInfo code
  unless info.levelParams.isEmpty do return .error "it is about any type"
  -- A definition that runs whatever number it gets does not name the number.
  let statement ← spelledOut (if info.type.isConstOf ``Nat then none else some code) shipped (← getConstInfo thm).type
  forallTelescope statement fun xs rest => do
    let values ← xs.filterM fun x => return !(← isProp (← inferType x))
    let all ← runsOf code shipped rest
    if let some reader ← readBy code shipped library values rest then
      if values.size == xs.size then return .ok s!"it says for every input what {reader} reads in the text"
    let mut why := "it runs it on no input of its own"
    for run in all do
      unless ← anyInput code values run do why := "it runs it only on inputs that somebody chose"; continue
      -- An assumption about the code itself, or about a value that the claim alone picks, is not one about its input.
      if ← xs.anyM fun x => return !(← runsOf code shipped (← inferType x)).isEmpty then return .error "it assumes something about its answer"
      let headType ← inferType run.head
      let said ← withLocalDeclD `g headType fun g => withLocalDeclD `r headType fun r => do
        let claim := statement.replace fun e => if e == run.head then some g else none
        provesSame (info.type.isConstOf ``Nat) g r claim xs run.inputs stop
      match said with
      | .ok how => return .ok how
      | .error problem => why := problem
    return .error why

end MutantKit.Unique

open MutantKit.Useless MutantKit.Unique in
unsafe def main (args : List String) : IO UInt32 := do
  let usage := "usage: Unique.lean steps|ask:<share>/<shares> <proof module> <code module>[;<code module>...] <library module>,... <file of theorems> <seconds>"
  let [question, proofs, code, library, path, seconds] := args | IO.eprintln usage; return 2
  initSearchPath (← findSysroot)
  enableInitializersExecution
  let shipped := (code.splitOn ";").toArray.map (·.toName)
  let library := ((library.splitOn ",").filter (· != "")).toArray.map (·.toName)
  let out ← IO.getStdout
  let shares := match ((question.drop 4).splitOn "/").map (·.toNat?) with
    | [some share, some shares] => (share, shares)
    | _ => (0, 1)
  besides proofs.toName do
    let all := theoremsOf (← getEnv) proofs.toName
    let thms ← wanted (if path == "-" then none else some path) all
    let mut number := 0
    for thm in thms do
      number := number + 1
      if question != "steps" && number % shares.2 != shares.1 then continue
      let (functions, speaks) ← tryCatchRuntimeEx (functionsOf shipped thm) fun _ => return (#[], true)
      if functions.isEmpty && speaks && question != "steps" then
        out.putStrLn s!"choice\t{privateToUserName thm}\tthe code\tit runs none of it"
      for name in functions do
        let stop := (← IO.monoMsNow) + 1000 * seconds.toNat!
        let step ← tryCatchRuntimeEx (step? shipped all thm name) fun _ => return none
        if question == "steps" then
          if let some step := step then out.putStrLn s!"{privateToUserName step}\t{privateToUserName thm}\t{name}"
          continue
        let said ← if let some step := step then pure (.ok s!"{privateToUserName step}") else withoutModifyingState do
          tryCatchRuntimeEx (leavesNone shipped library thm name stop) fun _ => return .error "the check ran out of steps"
        let (word, why) := match said with | .ok how => ("only", how) | .error why => ("choice", why)
        out.putStrLn s!"{word}\t{privateToUserName thm}\t{name}\t{(why.replace "\n" " ").take 200}"
        out.flush
    out.flush
  -- Threads that never end are still at work.
  IO.Process.exit 0
