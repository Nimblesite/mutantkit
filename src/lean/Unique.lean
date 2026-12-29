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

/-- The one definition that runs compiled code. Whatever else does, in whatever file, is written out until this is left, or shown to be `leaf`. -/
def machine : Name := `LlvmSubset.runFn

/-- Where a definition that takes a module and the number of a function gets each: the number is in the place right before the list of the
arguments. Nothing for a definition that takes no module, `none` for one that has no such place. -/
def runner? (name : Name) : MetaM (Option (Option (Nat × Nat))) := do
  let some (.defnInfo info) := (← getEnv).find? name | return none
  forallTelescopeReducing info.type fun xs _ => do
    let types ← xs.mapM fun x => do whnfR (← inferType x)
    let some module := types.findIdx? (·.isConstOf `LlvmSubset.Module) | return none
    let some args := types.findIdx? fun type => type.isAppOfArity ``List 1 && type.appArg!.isConstOf `LlvmSubset.Val | return some none
    return some (if 0 < args && types[args - 1]!.isConstOf ``Nat then some (module, args - 1) else none)

/-- What a list holds. A long one is written as several with `List.append` between them. -/
partial def elements (e : Expr) : Option (List Expr) :=
  if e.isAppOfArity ``List.append 3 then return (← elements e.appFn!.appArg!) ++ (← elements e.appArg!)
  else e.listLit?.map (·.2)

/-- Whether `whole`, which gives the function `at_` of `module` to `name`, runs the body that the module holds there and nothing else: for any
arguments it is the answer of the machine's own `runBlocks` on that body, from the empty memory. The machine calls this `runLeaf`. -/
def leaf (name module : Name) (at_ : Nat) : MetaM Bool := withLocalDeclD `args (mkApp (mkConst ``List [0]) (mkConst `LlvmSubset.Val)) fun args => do
  let env ← getEnv
  let some full := (env.find? name).map (·.type.getForallBinderNames.length) | return false
  unless full == 3 && [`LlvmSubset.runBlocks, `LlvmSubset.noCalls, `LlvmSubset.St.empty].all env.contains do return false
  let some body := (((env.find? module).bind (·.value?)).bind (·.getAppArgs[0]?)).bind elements >>= (·[at_]?) | return false
  let some (_, entry, _) := (← whnf (← mkAppM `LlvmSubset.Func.blocks #[body])).app3? ``List.cons | return false
  let given ← mkAppM ``List.zip #[← mkAppM `LlvmSubset.Block.params #[entry], args]
  let (depth, steps) := (← mkFreshExprMVar (mkConst ``Nat), ← mkFreshExprMVar (mkConst ``Nat))
  let ran ← mkAppM `LlvmSubset.runBlocks #[mkConst `LlvmSubset.noCalls, depth, body, steps, entry, given]
  let ran := mkApp ran (mkConst `LlvmSubset.St.empty)
  let answer ← withLocalDeclD `out (← whnf (← inferType ran)).appArg! fun out => do mkLambdaFVars #[out] (← mkAppM ``Prod.fst #[out])
  isDefEq (mkApp3 (mkConst name) (mkConst module) (mkNatLit at_) args) (← mkAppM ``Except.map #[answer, ran])

/-- The definitions of the proof files that lead to `code`, or to something that runs compiled code, written out. What runs compiled code stays as it is. -/
def spelledOut (code : Option Name) (shipped : Array Name) (e : Expr) : MetaM Expr := do
  let env ← getEnv
  let runs := (behind env shipped e).toArray.filter (· == machine)
  let reaches (name : Name) : Bool :=
    let there := behind env shipped (mkConst name)
    runs.any there.contains || match code with
    | some code => there.contains code
    | none => there.toList.any fun one => (codeModuleOf env one).any shipped.contains
  let opens (name : Name) : Bool := some name != code && name != machine && (codeModuleOf env name).any (besideCode shipped) && reaches name
  zetaReduce (← Core.betaReduce (← deltaExpand e opens))

/-- Whether something of a proof file or a library is made of the code, or of what runs compiled code, in a way that can't be written out: a
structure with the claim in a field, say. -/
partial def hides (shipped : Array Name) (name : Name) (seen : IO.Ref NameSet) : MetaM Bool := do
  let env ← getEnv
  if (← seen.get).contains name then return false
  seen.modify (·.insert name)
  let some home := codeModuleOf env name | return false
  if shipped.contains home || name == machine then return true
  unless besideCode shipped home do return false
  let some info := env.find? name | return false
  let parts : Array Expr := match info with
    | .thmInfo _ => #[]
    | .inductInfo one => #[one.type] ++ (one.ctors.filterMap fun ctor => (env.find? ctor).map ConstantInfo.type).toArray
    | other => #[other.type] ++ (other.value?.map (#[·])).getD #[]
  parts.anyM fun part => part.getUsedConstants.anyM fun one => hides shipped one seen

/-- A claim with all that it runs of compiled code worked out: the module is a shipped one, and the number of the function is written as the name
that the module has for it. Beside it is each function that it runs. An error says what can't be worked out. -/
partial def workedOut (shipped : Array Name) (e : Expr) : MetaM (Except String (Expr × Array Name)) := do
  let env ← getEnv
  let named := e.getUsedConstants
  let seen ← IO.mkRef {}
  for name in named do
    if name == machine || (codeModuleOf env name).any shipped.contains then continue
    if ← hides shipped name seen then return .error s!"{name} hides what it says of the code"
  let known ← IO.mkRef ({} : ExprStructMap Expr)
  let codes ← IO.mkRef (#[] : Array Name)
  let nameOf (module : Name) (number : Nat) : MetaM (Option Name) := do
    let all := ((codeModuleOf env module).bind env.getModuleIdx?).map fun index => env.header.moduleData[index.toNat]!.constNames
    let is (name : Name) : Bool := name.getPrefix == module.getPrefix && match env.find? name with
      | some (.defnInfo info) => info.type.isConstOf ``Nat && (info.value.nat? <|> info.value.rawNatLit?) == some number
      | _ => false
    return named.find? is <|> (all.getD #[]).find? is
  let refused {α : Type} (why : String) : ExceptT String MetaM α := ExceptT.mk (pure (.error why))
  let rec walk (e : Expr) : ExceptT String MetaM Expr := do
    if let some done := (← known.get)[ExprStructEq.mk e]? then return done
    let out ← match e with
      | .app .. => do
        let args := e.getAppArgs
        match ← (e.getAppFn.constName?.mapM fun name => runner? name : MetaM _) with
        | some (some place) =>
          let runs := e.getAppFn.constName!
          let some (module, index) := place | refused s!"nobody knows what {e.getAppFn.constName!} runs"
          let (some from_, some number) := (args[module]?, args[index]?) | refused "it hands on something that runs any function"
          let .const module' _ := from_ | refused "it runs a module that is not the shipped one"
          unless (codeModuleOf env module').any shipped.contains do refused "it runs a module that is not the shipped one"
          let code ← match number with
            | .const name _ => pure (some name)
            | other => do
              if other.hasLooseBVars then refused "it doesn't say which function it runs"
              let some value ← (do getNatValue? (← whnf other) : MetaM _) | refused "it doesn't say which function it runs"
              nameOf module' value
          let some code := code | refused "it runs a function without a name"
          unless (codeModuleOf env code).any shipped.contains && code.getPrefix == module'.getPrefix do refused "it runs a function without a name"
          let some at_ ← (do getNatValue? (← getConstInfo code).value! : MetaM _) | refused "it runs a function without a name"
          unless runs == machine || (← (leaf runs module' at_ : MetaM _)) do refused s!"nothing shows that {runs} runs the code"
          codes.modify fun all => if all.contains code then all else all.push code
          let mut out := #[]
          for (arg, i) in args.zipIdx do out := out.push (← if i == module then pure arg else if i == index then pure (mkConst code) else walk arg)
          return mkAppN e.getAppFn out
        | _ => return mkAppN (← walk e.getAppFn) (← args.mapM walk)
      | .const name _ => do
        if (← (runner? name : MetaM _)).isSome then refused "it hands on something that runs any function"
        let type := (← (getConstInfo name : MetaM _)).type
        if (codeModuleOf env name).any shipped.contains && (type.getUsedConstants.any (·.getRoot == `LlvmSubset) ||
            env.contains (name.getPrefix ++ `module) && !type.getUsedConstants.all [``Nat, ``Int].contains) then
          refused s!"it takes {name} out of the module"
        return e
      | .lam n t b i => return .lam n (← walk t) (← walk b) i
      | .forallE n t b i => return .forallE n (← walk t) (← walk b) i
      | .letE n t v b i => return .letE n (← walk t) (← walk v) (← walk b) i
      | .mdata d b => return .mdata d (← walk b)
      | .proj n i b => return .proj n i (← walk b)
      | _ => return e
    known.modify (·.insert (ExprStructEq.mk e) out)
    return out
  match ← (walk e).run with
    | .ok out => return .ok (out, ← codes.get)
    | .error why => return .error why

/-- One run of the shipped code in a claim, `whole`, and what it gets there. -/
structure Run where
  whole : Expr
  /-- `whole` without its inputs: the function itself, or what runs the function of that number of a compiled module. -/
  head : Expr
  inputs : Array Expr

/-- Runs of `code` in `e`. Compiled code goes by a number, in the place where the machine looks for it and nowhere else. -/
def runsOf (code : Name) (e : Expr) : MetaM (Array Run) := do
  let info ← getConstInfo code
  let numbered := info.type.isConstOf ``Nat
  let arity ← forallTelescope info.type fun xs _ => return xs.size
  let found ← IO.mkRef #[]
  e.forEach fun part => do
    if part.hasLooseBVars then return
    if !numbered then
      if part.isAppOfArity code arity then found.modify (·.push { whole := part, head := part.getAppFn, inputs := part.getAppArgs })
    else if let some name := part.getAppFn.constName? then
      let some (some (module, index)) ← runner? name | return
      let args := part.getAppArgs
      let full ← forallTelescopeReducing (← getConstInfo name).type fun xs _ => return xs.size
      unless args.size == full && args[module]!.isConstOf (code.getPrefix ++ `module) && args[index]!.isConstOf code do return
      found.modify (·.push { whole := part, head := mkAppN part.getAppFn (args.extract 0 (index + 1)), inputs := args.extract (index + 1) args.size })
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
def functionsOf (shipped : Array Name) (thm : Name) : MetaM (Except String (Array Name × Bool)) := do
  let env ← getEnv
  let (type, runs) ← match ← workedOut shipped (← spelledOut none shipped (← getConstInfo thm).type) with
    | .ok worked => pure worked
    | .error why => return .error why
  let mut out := #[]
  let mut speaks := false
  for name in namedCode env shipped type do
    speaks := true
    -- A module and the bodies in it do nothing until something runs one by its number.
    let kind := (← getConstInfo name).type
    if kind.getAppFn.constName?.any (·.getRoot == `LlvmSubset) then continue
    if !kind.isConstOf ``Nat || runs.contains name then out := out.push name
  return .ok (out ++ runs.filter (!out.contains ·), speaks || !runs.isEmpty)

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
    for run in ← runsOf code rest do
      unless ← anyInput code values run do continue
      if ← xs.anyM fun x => return !(← runsOf code (← inferType x)).isEmpty then continue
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
def readBy (code : Name) (library : Array Name) (values : Array Expr) (rest : Expr) : MetaM (Option Name) := do
  let env ← getEnv
  let some (_, left, right) := rest.eq? | return none
  let runs ← runsOf code rest
  let some run := runs[0]? | return none
  unless runs.size == 1 && (← runsOf code right).isEmpty && (← anyInput code values run) do return none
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
  let numbered := info.type.isConstOf ``Nat
  let mut statement ← spelledOut (if numbered then none else some code) shipped (← getConstInfo thm).type
  if numbered then
    match ← workedOut shipped statement with
      | .ok (worked, _) => statement := worked
      | .error why => return .error why
  forallTelescope statement fun xs rest => do
    let values ← xs.filterM fun x => return !(← isProp (← inferType x))
    let all ← runsOf code rest
    if let some reader ← readBy code library values rest then
      if values.size == xs.size then return .ok s!"it says for every input what {reader} reads in the text"
    let mut why := "it runs it on no input of its own"
    for run in all do
      unless ← anyInput code values run do why := "it runs it only on inputs that somebody chose"; continue
      -- An assumption about the code itself, or about a value that the claim alone picks, is not one about its input.
      if ← xs.anyM fun x => return !(← runsOf code (← inferType x)).isEmpty then return .error "it assumes something about its answer"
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
      let (functions, speaks) ← match ← tryCatchRuntimeEx (functionsOf shipped thm) fun _ => return .error "the check ran out of steps" with
        | .ok found => pure found
        | .error why =>
          if question != "steps" then out.putStrLn s!"choice\t{privateToUserName thm}\tthe code\t{(why.replace "\n" " ").take 200}"
          continue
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
