import Inputs
/-! # Useless versions of a definition, and whether a statement still holds for them [PROVER-EMPTY] [PROVER-JOINT] -/
open Lean Meta Elab

namespace MutantKit.Useless

/-- Useless code for one definition, written over the definition's own universe names. -/
structure Useless where
  label : String
  levels : List Name
  value : Expr
  /-- Whether the code answers a value of any type its caller names, and this is an answer for `Nat` alone. -/
  forNat : Bool := false

def codeModuleOf (env : Environment) (name : Name) : Option Name := do
  let idx ← env.getModuleIdxFor? name
  env.header.modules[idx.toNat]?.map (·.module)

/-- Whether a definition only names a type, which answers nothing: there is no useless version of it. -/
def namesType (info : ConstantInfo) : Bool :=
  match info.type.getForallBody with
  | .sort level => !level.isZero
  | _ => false

/-- The definitions of the code modules a statement names, in the order of their names. -/
def namedCode (env : Environment) (code : Array Name) (type : Expr) : Array Name :=
  let isCode (c : Name) : Bool :=
    -- What Lean makes for each type, so that something can tell its values apart, nobody wrote.
    !c.isInternal && !env.isProjectionFn c && !isInstanceCore env c && !isAuxRecursor env c && !isNoConfusion env c &&
      (match env.find? c with | some info@(.defnInfo _) => !namesType info | _ => false) &&
      (match codeModuleOf env c with | some m => code.contains m | none => false)
  (type.getUsedConstants.filter isCode).qsort Name.lt

def sameAnswers (type : Expr) : MetaM (Array (String × Expr)) := do
  let type ← whnfR type
  if type.isProp then return #[("False", mkConst ``False), ("True", mkConst ``True)]
  let mut out : Array (String × Expr) := #[]
  for n in [0, 1] do
    if let some v ← ofNat? type n then out := out.push (s!"{n}", v)
  if out.isEmpty then
    if let .const typeName levels := type.getAppFn then
      if let some (.inductInfo info) := (← getEnv).find? typeName then
        for ctor in info.ctors do
          let ctorExpr := mkAppN (mkConst ctor levels) (type.getAppArgs[:info.numParams])
          if !(← inferType ctorExpr).isForall then out := out.push (s!"{← ppExpr ctorExpr}", ctorExpr)
  if out.isEmpty then
    for v in (← likelyValues #[] type).extract 0 2 do
      out := out.push (s!"{← ppExpr v}", v)
  if out.isEmpty then
    try
      let v ← mkAppOptM ``Inhabited.default #[type, none]
      out := out.push ("its type's default", v)
    catch _ => pure ()
  return out

/-- Useless code of the definition's own type that an input shows to differ from the definition. -/
def uselessOf (limits : Array Nat) (name : Name) : MetaM (Array Useless) := do
  let info ← getConstInfo name
  let levels := info.levelParams
  let real := mkConst name (levels.map mkLevelParam)
  let candidates ← forallTelescope info.type fun xs result => do
    let mut out : Array Useless := #[]
    for value in ← sameAnswers result do
      out := out.push { label := s!"always answers {value.1}", levels, value := ← mkLambdaFVars xs value.2 }
    let anyType ← xs.filterM fun x => return (← inferType x).isSort && !(← inferType x).isProp
    if out.isEmpty && anyType.any (fun x => result.containsFVar x.fvarId!) then
      for value in ← sameAnswers (result.replaceFVars anyType (anyType.map fun _ => mkConst ``Nat)) do
        out := out.push { label := s!"always answers {value.1}", levels, forNat := true, value := ← mkLambdaFVars xs value.2 }
    for x in xs, i in [0:xs.size] do
      if ← isDefEq (← inferType x) result then
        out := out.push { label := s!"hands back argument {i + 1}", levels, value := ← mkLambdaFVars xs x }
    return out
  let mut differing : Array Useless := #[]
  for candidate in candidates do
    let same ← forallTelescope info.type fun xs _ => do
      mkForallFVars xs (← mkEq (mkAppN real xs) (candidate.value.beta xs))
    if (← falseAt? limits (← IO.mkRef 0) (atNat (lowest same)) #[]).isSome then differing := differing.push candidate
  return differing

def replaceCode (statement : Expr) (code : Array (Name × Useless)) : CoreM Expr := do
  let replaced := statement.replace fun e =>
    match e with
    | .const c given => (code.find? (·.1 == c)).map fun (_, u) => u.value.instantiateLevelParams u.levels given
    | _ => none
  Core.betaReduce replaced

def joint (choices : Array (Name × Array Useless)) : Array (Array (Name × Useless)) :=
  choices.foldl (init := #[#[]]) fun rows (name, options) =>
    rows.flatMap fun row => options.map fun option => row.push (name, option)

def describe (row : Array (Name × Useless)) : String :=
  ", ".intercalate (row.toList.map fun (name, u) => s!"{name} {u.label}")

/-- [PROVER-ASSUMPTIONS] How Lean's kernel shows that no input ever meets what the theorem assumes about this code, if it does. -/
def neverHolds? (code : Array Name) (thm : Name) : MetaM (Option String) := do
  let env ← getEnv
  let type := (← getConstInfo thm).type
  let some empty ← assumptionsFail type | return none
  if let some (how, _) ← holdsBy? empty then return some how
  -- The code's own definitions written out, one layer after another, as far as they are not recursive.
  let spelled ← deltaExpand empty fun name => (namedCode env code (mkConst name)).contains name
  if spelled == empty then return none
  return (← holdsBy? (← Core.betaReduce spelled)).map (·.1)

inductive Verdict where
  | noticed | staysTrue | undecided | namesNoCode
  deriving BEq

def Verdict.text : Verdict → String
  | .noticed => "NOTICES USELESS CODE"
  | .staysTrue => "STAYS TRUE FOR USELESS CODE"
  | .undecided => "UNDECIDED"
  | .namesNoCode => "NAMES NO CODE"

/-- One theorem: every named definition useless together, then each alone; only the first decides the verdict. -/
def judge (code : Array Name) (thm : Name) : MetaM Verdict := do
  let env ← getEnv
  let info ← getConstInfo thm
  let names := namedCode env code info.type
  IO.println s!"THEOREM {privateToUserName thm}"
  if names.isEmpty then
    IO.println "  its statement names no definition of the code"
    return .namesNoCode
  let limits := limitsOf env info.type names
  let mut choices : Array (Name × Array Useless) := #[]
  for name in names do
    let options ← uselessOf limits name
    if options.isEmpty then
      IO.println s!"  UNDECIDED no useless code that an input tells from {name} was found"
      return .undecided
    choices := choices.push (name, options)
  let rows := joint choices
  if rows.size > maxJoint then
    IO.println s!"  UNDECIDED {rows.size} joint replacements are more than {maxJoint}"
    return .undecided
  let mut verdict := Verdict.noticed
  let mut caught := 0
  for row in rows do
    let statement ← replaceCode info.type row
    let statement ← if row.any (·.2.forNat) then Core.betaReduce (atNat (lowest statement)) else pure statement
    if !(← isTypeCorrect statement) then
      IO.println s!"  UNDECIDED {describe row}: the statement asks the code about another type than Nat"
      if verdict == .noticed then verdict := .undecided
      continue
    match ← decide limits statement with
    | .falseAt _ => caught := caught + 1
    | .holds how =>
      IO.println s!"  LET THROUGH {describe row}: the statement still holds (proved by {how})"
      verdict := .staysTrue
    | .undecided why =>
      IO.println s!"  UNDECIDED {describe row}: {why}"
      if verdict == .noticed then verdict := .undecided
  IO.println s!"  CAUGHT {caught} of {rows.size} useless versions of {", ".intercalate (names.toList.map toString)}, each by an input that makes the statement false"
  return verdict

/-- The input that the assumption `x = v` or `v = x` leaves for `x`, when `v` is one value. -/
def pinnedBy (assumption : Expr) : Option (Expr × Expr) := do
  let (_, a, b) ← assumption.eq?
  if a.isFVar && !b.hasFVar then return (a, b)
  if b.isFVar && !a.hasFVar then return (b, a)
  none

/-- The functions of the code that a statement calls only on inputs that its author chose. `x = 0 → f x ≥ 0` is `f 0 ≥ 0` in other
words, so an input that an assumption pins to one value is chosen too. Each function is asked for itself: a claim about every input of one
says nothing about another. `statement` has the definitions of the proof files written out. -/
def picksInputs (code : Array Name) (statement : Expr) : MetaM (Array Name) :=
  forallTelescope statement fun xs shown => do
    let assumed ← xs.mapM (inferType ·)
    let pins := assumed.filterMap pinnedBy
    let parts := (assumed.push shown).map (·.replaceFVars (pins.map (·.1)) (pins.map (·.2)))
    let env ← getEnv
    -- A function of a compiled module goes by its number, so a call hands that number to what runs the module. Without a list of
    -- inputs that has something in it, there was nothing to choose.
    let calls (name : Name) (numbered : Bool) (e : Expr) := e.isApp && (e.getAppFn.isConstOf name ||
      (numbered && e.getAppArgs.any (·.isConstOf name) && e.getAppArgs.any (·.isAppOf ``List.cons)))
    return code.filter fun name =>
      let called := calls name ((env.find? name).any (·.type.isConstOf ``Nat))
      let free (e : Expr) := called e && e.getAppArgs.any fun arg => arg.hasLooseBVars || arg.hasFVar
      parts.any (·.find? called |>.isSome) && parts.all (·.find? free |>.isNone)

/-- Whether a module is neither the code nor part of Lean: a proof file, a helper of one, the machine that runs compiled code. -/
def besideCode (code : Array Name) (home : Name) : Bool := !code.contains home && ![`Init, `Std, `Lean].contains home.getRoot

/-- Everything a statement reaches through the definitions of the proof files and of the machine that runs compiled code. -/
partial def behind (env : Environment) (code : Array Name) (e : Expr) (seen : NameSet := {}) : NameSet :=
  e.getUsedConstants.foldl (init := seen) fun seen name =>
    if seen.contains name then seen else
      match codeModuleOf env name, env.find? name with
      | some home, some (.defnInfo info) =>
        if besideCode code home then behind env code info.value (seen.insert name) else seen.insert name
      | _, _ => seen.insert name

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

/-- Whether `name`, given any module and the number `at_`, runs the body that this module holds there and nothing else: for any arguments it is
the answer of the machine's own `runBlocks` on that body, from the empty memory. The machine calls this `runLeaf`. The module is a list of
variables here, so a body that somebody typed beside it is not that body, whatever ships today. -/
def leaf (name : Name) (at_ : Nat) : MetaM Bool := do
  let env ← getEnv
  let some full := (env.find? name).map (·.type.getForallBinderNames.length) | return false
  unless full == 3 && [`LlvmSubset.runBlocks, `LlvmSubset.noCalls, `LlvmSubset.St.empty].all env.contains do return false
  let (func, block) := (mkConst `LlvmSubset.Func, mkConst `LlvmSubset.Block)
  let list (type : Expr) := mkApp (mkConst ``List [0]) type
  let before : Array (Name × (Array Expr → MetaM Expr)) := (List.range at_).toArray.map fun i => (Name.mkSimple s!"before{i}", fun _ => pure func)
  let behind : Array (Name × (Array Expr → MetaM Expr)) := #[(`after, fun _ => pure (list func)), (`entry, fun _ => pure block),
    (`rest, fun _ => pure (list block)), (`args, fun _ => pure (list (mkConst `LlvmSubset.Val)))]
  withLocalDeclsD (before ++ behind) fun xs => do
    let (after, entry, rest, args) := (xs[at_]!, xs[at_ + 1]!, xs[at_ + 2]!, xs[at_ + 3]!)
    let cons (type one all : Expr) := mkApp3 (mkConst ``List.cons [0]) type one all
    let body ← mkAppM `LlvmSubset.Func.mk #[cons block entry rest]
    let module ← mkAppM `LlvmSubset.Module.mk #[(xs.extract 0 at_).foldr (cons func) (cons func body after)]
    let given ← mkAppM ``List.zip #[← mkAppM `LlvmSubset.Block.params #[entry], args]
    let (depth, steps) := (← mkFreshExprMVar (mkConst ``Nat), ← mkFreshExprMVar (mkConst ``Nat))
    let ran := mkApp (← mkAppM `LlvmSubset.runBlocks #[mkConst `LlvmSubset.noCalls, depth, body, steps, entry, given]) (mkConst `LlvmSubset.St.empty)
    let answer ← withLocalDeclD `out (← whnf (← inferType ran)).appArg! fun out => do mkLambdaFVars #[out] (← mkAppM ``Prod.fst #[out])
    isDefEq (mkApp3 (mkConst name) module (mkNatLit at_) args) (← mkAppM ``Except.map #[answer, ran])

/-- What a statement runs compiled code with: the machine and all that it is made of, and each definition that is shown to run what any module holds at the numbers that
the statement and its definitions name. No folder and no name makes a definition one of these. -/
def machines (code : Array Name) (e : Expr) : MetaM (Array Name) := do
  let env ← getEnv
  let reached := (behind env code e).toArray
  let numbers ← reached.filterMapM fun name => do
    let some (.defnInfo info) := env.find? name | return none
    if info.type.isConstOf ``Nat && (codeModuleOf env name).any code.contains then getNatValue? info.value else return none
  let leaves ← reached.filterM fun name => do
    if name == machine || !((← runner? name) matches some (some _)) then return false
    return !numbers.isEmpty && (← numbers.toList.eraseDups.allM fun at_ => tryCatchRuntimeEx (leaf name at_) fun _ => return false)
  return leaves ++ (behind env code (mkConst machine)).toArray

/-- Whether an expression speaks of every input, or of some input. -/
def quantifies (e : Expr) : Bool := (e.find? fun e => e.isForall || e.isAppOf ``Exists).isSome

/-- Whether a function of a compiled module, by its number, takes an input. -/
def takesInput (name : Name) : MetaM Bool := do
  let some value := (← getConstInfo name).value? | return false
  let some number ← getNatValue? value | return false
  let func := name.getPrefix ++ Name.mkSimple s!"fn{number}"
  unless (← getEnv).contains func do return false
  let field (name : Name) (of : Expr) : MetaM Expr := do whnf (← mkAppM name #[of])
  let blocks ← field `LlvmSubset.Func.blocks (mkConst func)
  let some (_, entry, _) := blocks.app3? ``List.cons | return false
  return !(← field `LlvmSubset.Block.params entry).isAppOf ``List.nil

/-- Whether a statement runs a function that takes an input, and neither it nor a claim that it spells out speaks of every
input: whatever that function gets was written down by the author. A claim about the text of the code runs nothing. -/
def closedOverInputs (code : Array Name) (statement : Expr) : MetaM Bool := do
  if quantifies statement then return false
  let env ← getEnv
  let reached := (behind env code statement).toList
  let claims := reached.filterMap fun name => match env.find? name with
    | some (.defnInfo info) => if (codeModuleOf env name).any (besideCode code) && info.type.getForallBody.isProp then some info.value else none
    | _ => none
  if claims.any quantifies then return false
  let runs := reached.contains machine || reached.contains `LlvmSubset.runBlocks
  (reached.filter fun name => (codeModuleOf env name).any code.contains).anyM fun name => do
    let info ← getConstInfo name
    if info.type.isConstOf ``Nat then return runs && (← takesInput name) else return info.type.isForall && !(namesType info)

/-- The last parts of the names Lean gives the facts it writes by itself about a definition or a constructor. -/
def writtenByLean : List String := ["injEq", "inj", "sizeOf_spec", "eq_def", "eq_unfold", "induct", "induct_unfolding", "fun_cases", "fun_cases_unfolding", "noConfusion", "ext", "ext_iff", "congr_simp"]

/-- A fact Lean wrote by itself, not a theorem anybody stated: one of its names, under something that exists. -/
def generated (env : Environment) (name : Name) : Bool :=
  match name with
  | .str (.str _ "brecOn") _ => true
  | .str parent last =>
    (env.find? parent).isSome && (writtenByLean.contains last || (last.startsWith "eq_" && (last.drop 3).all Char.isDigit))
  | _ => false

/-- A name Lean made up for a piece of something else: a part starting with `_`, or `match_1`, `proof_2`. -/
def isDetail (name : Name) : Bool :=
  name.isInternal || name.components.any fun part =>
    let text := part.toString
    ["match_", "proof_"].any fun lead => text.startsWith lead && (text.drop lead.length).all Char.isDigit

/-- Every theorem of the proof module, private ones too: a private theorem is judged like any other. -/
def theoremsOf (env : Environment) (proofs : Name) : Array Name :=
  let keep (name : Name) : Bool :=
    match env.find? name with
    | some (.thmInfo _) => !isDetail (privateToUserName name) && !generated env name
    | _ => false
  let found : Array Name := match env.getModuleIdx? proofs with
    | some idx =>
      env.header.moduleData[idx.toNat]!.constNames.foldl (init := (#[] : Array Name)) fun acc name =>
        if keep name then acc.push name else acc
    | none =>
      env.constants.fold (init := (#[] : Array Name)) fun acc name _ =>
        if codeModuleOf env name == some proofs && keep name then acc.push name else acc
  found.qsort Name.lt

def wanted (path : Option String) (all : Array Name) : IO (Array Name) := do
  let some path := path | return all
  let lines := (← IO.FS.lines path).map trimmed |>.filter (· ≠ "")
  let mut out := #[]
  for line in lines do
    match all.find? fun name => (privateToUserName name).toString == line with
    | some name => out := out.push name
    | none => throw (IO.userError s!"{path} names {line}, which is not a theorem of the proof module")
  return out

/-- One theorem within its time. Running out of time, of steps or of depth is UNDECIDED, and the run goes on. -/
def judgeInTime (clock : Clock) (seconds : Nat) (code : Array Name) (thm : Name) : MetaM Verdict :=
  inTime clock seconds .undecided (judge code thm) fun problem => do
    if problem.isInterrupt then IO.println s!"  UNDECIDED it used up its {seconds} seconds of steps"
    else IO.println s!"  UNDECIDED the check stopped: {← problem.toMessageData.toString}"

end MutantKit.Useless
