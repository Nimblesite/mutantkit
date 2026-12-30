import Judge
/-!
# Small edits [OPERATOR-KINDS]: change, add and remove inside a definition, one at a time

An edit of code is judged against every theorem that names it, and dropped only when Lean's kernel accepts a proof that
it answers the same.
-/
open Lean Meta Elab

namespace MutantKit.Useless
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
  if type.isSort && !type.isProp then return false
  if (← isClass? type).isSome then return false
  if ← isProof e then return false
  return true

/-- What answers the same whichever operand comes first. -/
def eitherWay : List Name := [``HAdd.hAdd, ``HMul.hMul, ``and, ``or, ``And, ``Or, ``Eq, ``Ne, ``BEq.beq, ``bne]

/-- A number that somebody wrote down. -/
def isNumeral (e : Expr) : Bool := e.isAppOfArity ``OfNat.ofNat 3 || e.isRawNatLit

/-- The edits of this expression itself: the operator changed, its operands swapped, an operand kept alone, a constant in its place, a
number one higher or lower, another input of the same type, a negation added. -/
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
    if args.size ≥ 2 && !isNumeral e && !eitherWay.contains head then
      let (left, right) := (args[args.size - 2]!, args[args.size - 1]!)
      if left != right && (← isCodePart left) && (← isCodePart right) && (← isDefEq (← inferType left) (← inferType right)) then
        let swapped := mkAppN e.getAppFn ((args.set! (args.size - 2) right).set! (args.size - 1) left)
        out := out.push { kind := "change", label := s!"`{shown}` -> `{← ppExpr swapped}`", value := swapped }
  if isNumeral e then
    let written := if e.isApp then e.getAppArgs[1]! else e
    if let some n := written.rawNatLit? then
      for other in if n == 0 then [1] else [n + 1, n - 1] do
        if let some value ← ofNat? type other then
          out := out.push { kind := "constant", label := s!"`{shown}` -> `{other}`", value }
  if e.isApp && !isNumeral e then
    for arg in e.getAppArgs do
      if (← isCodePart arg) && (← isDefEq (← inferType arg) type) then
        out := out.push { kind := "remove", label := s!"`{shown}` -> `{← ppExpr arg}`", value := arg }
  unless type.isProp do
    for (name, constant) in ← sameAnswers type do
      -- No deeper: Lean unfolds the largest word one by one to compare it with zero.
      unless ← withReducible (isDefEq constant e) do
        out := out.push { kind := "constant", label := s!"`{shown}` -> `{name}`", value := constant }
  if e.isFVar then
    for other in ← getLCtx do
      if other.isImplementationDetail || other.fvarId == e.fvarId! || other.binderInfo.isInstImplicit then continue
      if ← isDefEq other.type type then
        out := out.push { kind := "input", label := s!"`{shown}` -> `{other.userName}`", value := other.toExpr }
  if type.isConstOf ``Bool then
    out := out.push { kind := "add", label := s!"`{shown}` -> `!({shown})`", value := mkApp (mkConst ``not) e }
  return out

/-- Every single edit of an expression, in it, in a part of it or inside a function it writes. -/
partial def editsOf (e : Expr) : MetaM (Array Edit) := do
  let here ← editsHere e
  if isNumeral e then return here
  match e with
  | .app .. =>
    -- Only what somebody wrote is edited: not half an application, a type, a proof, or how Lean decides a condition.
    let args := e.getAppArgs
    let mut out := here
    for i in [0:args.size] do
      let type ← whnfR (← inferType args[i]!)
      if type.getForallBody.isSort && !type.isProp then continue
      if (← isClass? type).isSome || (← isProof args[i]!) then continue
      out := out ++ (← editsOf args[i]!).map fun edit => { edit with value := mkAppN e.getAppFn (args.set! i edit.value) }
    return out
  | .lam name domain body info =>
    return here ++ (← withLocalDecl name info domain fun x => do
      (← editsOf (body.instantiate1 x)).mapM fun edit => return { edit with value := ← mkLambdaFVars #[x] edit.value })
  | .mdata data b => return here ++ (← editsOf b).map fun edit => { edit with value := .mdata data edit.value }
  | _ => return here

/-- The expression with every `let` written out, so an edit reaches what the `let` named. -/
partial def withoutLets (e : Expr) : Expr :=
  e.replace fun
    | .letE _ _ value body _ => some (withoutLets (body.instantiate1 value))
    | _ => none

/-- After an edit, an argument Lean had found by itself (how to decide a condition, how to add) may no longer fit
the edited code, and neither may a field that the structure works out from the edited one. Each of those is found again;
an edit is dropped only when Lean cannot find one. -/
def refit (e : Expr) : MetaM Expr :=
  Meta.transform e (post := fun e => do
    unless e.isApp do return .done e
    let mut args := e.getAppArgs
    let mut type ← inferType e.getAppFn
    for i in [0:args.size] do
      let .forallE _ domain range binder ← whnf type | break
      -- No deeper: whether `n > 9223372036854775807` is also `n > 0` takes Lean for ever.
      if !(← withReducible (isDefEq (← inferType args[i]!) domain)) then
        if binder.isInstImplicit then args := args.set! i (← synthInstance domain)
        else if let some written ← fieldAt? e.getAppFn args i then args := args.set! i written
      type := range.instantiate1 args[i]!
    return .done (mkAppN e.getAppFn args))

where
  /-- What the structure works out for its field at argument `i`, when `e` makes a structure. -/
  fieldAt? (head : Expr) (args : Array Expr) (i : Nat) : MetaM (Option Expr) := do
    let some (.ctorInfo info) := head.constName?.bind (← getEnv).find? | return none
    if i < info.numParams then return none
    writtenDefault? (mkAppN head (args.extract 0 info.numParams)) (args.extract info.numParams i)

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

end MutantKit.Useless
