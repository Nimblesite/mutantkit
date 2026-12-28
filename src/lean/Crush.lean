import Inputs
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

/-- Useless code for one definition, written over the definition's own universe names. -/
structure Useless where
  label : String
  levels : List Name
  value : Expr
  /-- Whether the code answers a value of any type its caller names, and this is an answer for `Nat` alone. -/
  forNat : Bool := false

def codeModuleOf (env : Environment) (name : Name) : Option Name := do
  let idx ← env.getModuleIdxFor? name
  env.header.moduleNames[idx.toNat]?

/-- Whether a definition only names a type, which answers nothing: there is no useless version of it. -/
def namesType (info : ConstantInfo) : Bool :=
  match info.type.getForallBody with
  | .sort level => !level.isZero
  | _ => false

/-- The definitions of the code modules a statement names, in the order of their names. -/
def namedCode (env : Environment) (code : Array Name) (type : Expr) : Array Name :=
  let isCode (c : Name) : Bool :=
    !c.isInternal && !env.isProjectionFn c && !isInstanceCore env c &&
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

/-! ## Small edits [OPERATOR-KINDS]: change, add and remove inside a definition, one at a time -/

def swaps : List (Name × Name) := [
  (``HAdd.hAdd, ``HSub.hSub), (``HSub.hSub, ``HAdd.hAdd), (``HMul.hMul, ``HAdd.hAdd), (``HDiv.hDiv, ``HMul.hMul),
  (``HMod.hMod, ``HDiv.hDiv), (``and, ``or), (``or, ``and), (``And, ``Or), (``Or, ``And),
  (``LT.lt, ``LE.le), (``LE.le, ``LT.lt), (``LT.lt, ``GE.ge), (``LE.le, ``GT.gt), (``GT.gt, ``GE.ge),
  (``GE.ge, ``GT.gt), (``GT.gt, ``LE.le), (``GE.ge, ``LT.lt), (``BEq.beq, ``bne), (``bne, ``BEq.beq),
  (``Eq, ``Ne), (``Ne, ``Eq)]

structure Edit where
  kind : String
  label : String
  value : Expr

def isCodePart (e : Expr) : MetaM Bool := do
  let type ← inferType e
  if type.isSort then return false
  if (← isClass? type).isSome then return false
  if ← isProof e then return false
  return true

/-- The edits of this expression itself: the operator changed, an operand kept alone, a constant in its place,
a negation added. -/
def editsHere (e : Expr) : MetaM (Array Edit) := do
  unless ← isCodePart e do return #[]
  let type ← inferType e
  let shown ← ppExpr e
  let mut out : Array Edit := #[]
  if let .const head _ := e.getAppFn then
    let args := e.getAppArgs
    for (was, becomes) in swaps do
      if head == was && args.size ≥ 2 then
        try
          let swapped ← mkAppM becomes #[args[args.size - 2]!, args[args.size - 1]!]
          out := out.push { kind := "change", label := s!"`{shown}` -> `{← ppExpr swapped}`", value := swapped }
        catch _ => pure ()
  if e.isApp then
    for arg in e.getAppArgs do
      if (← isCodePart arg) && (← isDefEq (← inferType arg) type) then
        out := out.push { kind := "remove", label := s!"`{shown}` -> `{← ppExpr arg}`", value := arg }
  unless type.isProp do
    for (name, constant) in ← sameAnswers type do
      unless ← isDefEq constant e do
        out := out.push { kind := "constant", label := s!"`{shown}` -> `{name}`", value := constant }
  if type.isConstOf ``Bool then
    out := out.push { kind := "add", label := s!"`{shown}` -> `!({shown})`", value := mkApp (mkConst ``not) e }
  return out

/-- Every single edit of an expression, in it or in a part of it. Parts under a binder are not reached. -/
partial def editsOf (e : Expr) : MetaM (Array Edit) := do
  let here ← editsHere e
  match e with
  | .app f a =>
    let inF := (← editsOf f).map fun edit => { edit with value := .app edit.value a }
    let inA := (← editsOf a).map fun edit => { edit with value := .app f edit.value }
    return here ++ inF ++ inA
  | .mdata data b => return here ++ (← editsOf b).map fun edit => { edit with value := .mdata data edit.value }
  | _ => return here

/-- The expression with every `let` written out, so an edit reaches what the `let` named. -/
partial def withoutLets (e : Expr) : Expr :=
  e.replace fun
    | .letE _ _ value body _ => some (withoutLets (body.instantiate1 value))
    | _ => none

/-- After an edit, an argument Lean had found by itself (how to decide a condition, how to add) may no longer fit
the edited code. Each such argument is found again; an edit is dropped only when Lean cannot find one. -/
def refit (e : Expr) : MetaM Expr :=
  Meta.transform e (post := fun e => do
    unless e.isApp do return .done e
    let mut args := e.getAppArgs
    let mut type ← inferType e.getAppFn
    for i in [0:args.size] do
      let .forallE _ domain range binder ← whnf type | break
      if binder.isInstImplicit && !(← isDefEq (← inferType args[i]!) domain) then
        args := args.set! i (← synthInstance domain)
      type := range.instantiate1 args[i]!
    return .done (mkAppN e.getAppFn args))

def isRecursive (env : Environment) (name : Name) (value : Expr) : Bool :=
  value.getUsedConstants.any fun c =>
    c == name || isRecCore env c || c == ``WellFounded.fix || c.getString! == "brecOn" || c.getString! == "below"

/-- The well-typed single edits of a definition, as whole definitions. -/
def mutantsOf (name : Name) : MetaM (Option (Array Edit)) := do
  let info ← getConstInfo name
  let some value := info.value? | return none
  if !info.levelParams.isEmpty || isRecursive (← getEnv) name value then return none
  lambdaTelescope (withoutLets value) fun xs body => do
    let mut out : Array Edit := #[]
    for edit in ← editsOf body do
      let some fitted ← quietly (do return some (← refit edit.value)) | continue
      let whole ← mkLambdaFVars xs fitted
      if (← isTypeCorrect whole) && (← isDefEq (← inferType whole) info.type) then
        out := out.push { edit with value := whole }
    return some out

/-- The definitions of the code modules that `name` uses, at any depth, itself included. -/
partial def usedCode (env : Environment) (code : Array Name) (name : Name) (seen : Array Name := #[]) : Array Name :=
  if seen.contains name then seen else
    match env.find? name with
    | some info =>
      let direct := (info.value?.map fun value => namedCode env code value).getD #[]
      direct.foldl (fun acc used => usedCode env code used acc) (seen.push name)
    | none => seen

/-- The statement with `name` replaced by `mutant`, also where the statement reaches it through other code:
each definition of the code that uses `name` is written out in full first. -/
partial def replaceDeep (env : Environment) (code : Array Name) (name : Name) (mutant : Expr) (e : Expr) : Expr :=
  e.replace fun
    | .const c given =>
      if c == name then some mutant
      else if c != name && (usedCode env code c).contains name then
        (env.find? c).bind fun info => info.value?.map fun value =>
          replaceDeep env code name mutant (value.instantiateLevelParams info.levelParams given)
      else none
    | _ => none

inductive Fate where
  | killed (by_ : Name) | survived | equal | undecided (why : String)

/-- One mutant against every theorem that names its definition: killed by the first one an input makes false. -/
def fate (code : Array Name) (limits : Array Nat) (name : Name) (mutant : Expr) (theorems : Array Name) :
    MetaM Fate := do
  let info ← getConstInfo name
  let same ← forallTelescope info.type fun xs _ => do
    mkForallFVars xs (← mkEq (mkAppN (mkConst name) xs) (mutant.beta xs))
  if (← falseAt? limits (← IO.mkRef 0) same #[]).isNone then
    if (← holdsBy? same).isSome then return .equal
    return .undecided "no input tells it from the definition and no tactic proves them equal"
  let mut open_ : Option String := none
  for thm in theorems do
    let statement ← Core.betaReduce (replaceDeep (← getEnv) code name mutant (← getConstInfo thm).type)
    match ← decide limits statement with
    | .falseAt _ => return .killed thm
    | .holds _ => pure ()
    | .undecided why => open_ := some s!"{privateToUserName thm}: {why}"
  match open_ with
  | some why => return .undecided why
  | none => return .survived

structure Tally where
  killed : Nat := 0
  survived : Nat := 0
  equal : Nat := 0
  undecided : Nat := 0

/-- Every small edit of every definition the theorems name. Returns how many survived or were left undecided. -/
def smallEdits (code : Array Name) (theorems : Array Name) : MetaM Nat := do
  let env ← getEnv
  let mut named : Array (Name × Array Name) := #[]
  for thm in theorems do
    let direct := namedCode env code (← getConstInfo thm).type
    for name in direct.foldl (fun acc used => usedCode env code used acc) #[] do
      named := match named.findIdx? (·.1 == name) with
        | some i => named.modify i fun (n, ts) => (n, ts.push thm)
        | none => named.push (name, #[thm])
  let mut bad := 0
  let mut kills : Array (Name × Nat) := theorems.map (·, 0)
  for (name, about) in named do
    let some mutants ← mutantsOf name
      | IO.println s!"NOT MUTATED {name}: recursive, so its small edits were not made"
    let limits := about.foldl (init := limitsOf env (mkConst name) #[name]) fun acc thm =>
      match env.find? thm with
      | some info => (literalsOf info.type).foldl (fun a n => if a.contains n then a else a.push n) acc
      | none => acc
    let mut tally : Tally := {}
    for mutant in mutants do
      match ← fate code limits name mutant.value about with
      | .killed thm =>
        tally := { tally with killed := tally.killed + 1 }
        kills := kills.map fun (t, n) => if t == thm then (t, n + 1) else (t, n)
      | .equal => tally := { tally with equal := tally.equal + 1 }
      | .survived =>
        tally := { tally with survived := tally.survived + 1 }
        bad := bad + 1
        IO.println s!"SURVIVED {name} {mutant.kind} {mutant.label}: every theorem about it still holds"
      | .undecided why =>
        tally := { tally with undecided := tally.undecided + 1 }
        bad := bad + 1
        IO.println s!"UNDECIDED {name} {mutant.kind} {mutant.label}: {why}"
    IO.println s!"MUTANTS {name}: {mutants.size} made, {tally.killed} killed, {tally.survived} survived, {tally.equal} proven equal, {tally.undecided} undecided"
  for (thm, n) in kills do
    IO.println s!"KILLS {privateToUserName thm}: first to kill {n} small edits"
  return bad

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
  let found := env.constants.fold (init := #[]) fun acc name info =>
    match info with
    | .thmInfo _ =>
      if codeModuleOf env name == some proofs && !isDetail (privateToUserName name) && !generated env name
      then acc.push name else acc
    | _ => acc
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
    if problem.isInterrupt then IO.println s!"  UNDECIDED it took more than {seconds} seconds"
    else IO.println s!"  UNDECIDED the check stopped: {← problem.toMessageData.toString}"

def report (clock : Clock) (seconds : Nat) (code : Array Name) (theorems : Array Name) (listed edits : Bool) :
    MetaM UInt32 := do
  let mut failed := 0
  let mut counts : Array (Verdict × Nat) := #[(.noticed, 0), (.staysTrue, 0), (.undecided, 0), (.namesNoCode, 0)]
  for thm in theorems do
    let verdict ← judgeInTime clock seconds code thm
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

/-- Names each theorem whose assumptions no input meets. -/
def reportEmpty (clock : Clock) (seconds : Nat) (code : Array Name) (theorems : Array Name) : MetaM UInt32 := do
  let mut found : UInt32 := 0
  for thm in theorems do
    if let some how ← inTime clock seconds none (neverHolds? code thm) then
      IO.println s!"EMPTY {privateToUserName thm}: no input ever meets its assumptions (proved by {how})"
      found := 1
  return found

def usage : String :=
  "usage: lean --run Crush.lean <proof module> <code module>[,<code module>...] [--theorems <file>] [--useless-only] [--seconds <n>] [--list] [--assumptions]"

structure Options where
  list : Option String := none
  edits : Bool := true
  seconds : Nat := defaultSeconds
  names : Bool := false
  assumptions : Bool := false

def options : List String → Options → Option Options
  | [], o => some o
  | "--theorems" :: file :: rest, o => options rest { o with list := some file }
  | "--useless-only" :: rest, o => options rest { o with edits := false }
  | "--list" :: rest, o => options rest { o with names := true }
  | "--assumptions" :: rest, o => options rest { o with assumptions := true }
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
    let work := if o.assumptions then reportEmpty clock o.seconds code theorems
      else report clock o.seconds code theorems o.list.isSome o.edits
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
