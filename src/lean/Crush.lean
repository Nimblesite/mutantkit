import Lean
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

/-- At most this many inputs are tried for one statement before the search gives up. -/
def maxInputs : Nat := 4096

/-- At most this many values of one type are tried. -/
def maxValues : Nat := 12

/-- At most this many joint replacements of one statement. -/
def maxJoint : Nat := 256

/-- Steps one decision may take. -/
def decisionHeartbeats : Nat := 20000000

/-- Seconds one theorem may take unless `--seconds` says otherwise; past it the theorem is undecided. -/
def defaultSeconds : Nat := 60

/-- Useless code for one definition, written over the definition's own universe names. -/
structure Useless where
  label : String
  levels : List Name
  value : Expr

/-- Whether Lean's kernel accepts the declaration. `addDeclCore` gained an argument between Lean releases. -/
def kernelAccepts (env : Environment) (decl : Declaration) (stop : Option IO.CancelToken) : Bool := by
  first
    | exact (env.addDeclCore 0 decl stop).toBool
    | exact (env.addDeclCore 0 0 decl stop).toBool

/-- The text without the blanks around it. `String.trim` was renamed between Lean releases. -/
def trimmed (text : String) : String := by
  first
    | exact text.trimAscii.toString
    | exact text.trim

/-- An attempt that may fail, run out of steps or recurse too deep: each of those is no answer, never a crash. -/
def quietly {α : Type} (attempt : MetaM (Option α)) : MetaM (Option α) :=
  tryCatchRuntimeEx attempt fun _ => pure none

/-- Whether the time for this theorem is over. -/
def outOfTime : CoreM Bool := do
  match (← read).cancelTk? with
  | some token => token.isSet
  | none => pure false

/-- The universe names a statement still has. -/
def levelNames (p : Expr) : List Name := (collectLevelParams {} p).params.toList

/-- The statement in the lowest universes: an input that makes this false makes the statement false. -/
def lowest (p : Expr) : Expr :=
  let names := levelNames p
  p.instantiateLevelParams names (names.map fun _ => levelZero)

inductive Decision where
  | falseAt (input : String)
  | holds (how : String)
  | undecided (why : String)

instance : Inhabited Decision := ⟨.undecided "nothing was tried"⟩

/-- How many times a statement is unfolded to find how to evaluate it. -/
def unfoldings : Nat := 4

/-- The statement, unfolded until Lean knows how to evaluate it, and how. Fails when it never does. -/
def decidable (p : Expr) : Nat → MetaM (Expr × Expr)
  | 0 => return (p, ← synthInstance (mkApp (mkConst ``Decidable) p))
  | left + 1 => do
    try
      return (p, ← synthInstance (mkApp (mkConst ``Decidable) p))
    catch problem =>
      match ← unfoldDefinition? p with
      | some unfolded => decidable unfolded.headBeta left
      | none => throw problem

/-- A kernel-checked proof of a closed statement by evaluation, when evaluation says it is true. -/
def kernelProof? (p : Expr) : MetaM (Option Expr) := do
  let attempt : MetaM (Option Expr) := withCurrHeartbeats <| withTheReader Core.Context
      (fun c => { c with maxHeartbeats := decisionHeartbeats }) do
    if p.hasFVar || p.hasMVar then return none
    let (shape, inst) ← decidable p unfoldings
    let answer ← withAtLeastTransparency .default <| whnf (mkApp2 (mkConst ``Decidable.decide) shape inst)
    unless answer.isConstOf ``true do return none
    let refl := mkApp2 (mkConst ``Eq.refl [1]) (mkConst ``Bool) (mkConst ``true)
    let proof := mkApp3 (mkConst ``of_decide_eq_true) shape inst refl
    let name ← mkFreshUserName `mutantkit_check
    let decl := Declaration.thmDecl { name, levelParams := [], type := p, value := proof }
    return if kernelAccepts (← getEnv) decl (← readThe Core.Context).cancelTk? then some proof else none
  quietly attempt

def literalsOf (e : Expr) : Array Nat :=
  let found := e.foldConsts #[] fun _ acc => acc
  let rec go (e : Expr) (acc : Array Nat) : Array Nat :=
    match e with
    | .lit (.natVal n) => if acc.contains n then acc else acc.push n
    | .app f a => go a (go f acc)
    | .lam _ t b _ => go b (go t acc)
    | .forallE _ t b _ => go b (go t acc)
    | .letE _ t v b _ => go b (go v (go t acc))
    | .mdata _ b => go b acc
    | .proj _ _ b => go b acc
    | _ => acc
  go e found

/-- Every number worth trying: 0, 1, 2, and each number written in the code or the statement with its neighbours. -/
def likelyNats (limits : Array Nat) : Array Nat := Id.run do
  let mut out : Array Nat := #[0, 1, 2]
  for n in limits do
    for m in [n - 1, n, n + 1] do
      unless out.contains m do out := out.push m
  return out

def ofNat? (type : Expr) (n : Nat) : MetaM (Option Expr) := do
  try
    let e ← mkAppOptM ``OfNat.ofNat #[type, mkRawNatLit n, none]
    return some e
  catch _ => return none

def named? (type : Expr) (field : String) : MetaM (Option Expr) := do
  let .const typeName _ := type.getAppFn | return none
  let name := typeName ++ Name.mkSimple field
  match (← getEnv).find? name with
  | some info =>
    if info.levelParams.isEmpty && (← isDefEq info.type type) then return some (mkConst name) else return none
  | none => return none

def tactics : CoreM (Array (String × Syntax)) := do
  return #[
    ("rfl", ← `(tactic| (intros; rfl))),
    ("decide", ← `(tactic| decide)),
    ("simp", ← `(tactic| simp)),
    ("simp_all", ← `(tactic| (intros; simp_all))),
    ("omega", ← `(tactic| (intros; omega))),
    ("cases and simp", ← `(tactic| (intros; constructor <;> simp_all))),
    ("grind", ← `(tactic| grind))]

/-- A kernel-checked proof that the statement holds, by one of a fixed list of tactics. -/
def holdsBy? (p : Expr) : MetaM (Option (String × Expr)) := do
  for (label, tactic) in ← tactics do
    let attempt : MetaM (Option Expr) := withCurrHeartbeats <| withTheReader Core.Context
        (fun c => { c with maxHeartbeats := decisionHeartbeats }) do
      let goal ← mkFreshExprMVar p
      let run : TermElabM Unit := do
        let left ← Tactic.run goal.mvarId! (Tactic.evalTactic tactic)
        unless left.isEmpty do throwError "goals left"
      run.run' {} {}
      let proof ← instantiateMVars goal
      if proof.hasMVar || proof.hasSyntheticSorry || proof.hasSorry then return none
      let name ← mkFreshUserName `mutantkit_holds
      let decl := Declaration.thmDecl { name, levelParams := levelNames p, type := p, value := proof }
      return if kernelAccepts (← getEnv) decl (← readThe Core.Context).cancelTk? then some proof else none
    if ← outOfTime then return none
    let saved ← saveState
    let found ← quietly attempt
    saved.restore
    if let some proof := found then return some (label, proof)
  return none

/-- A kernel-checked proof of a closed statement: by evaluation, else by the tactics. -/
def closedProof? (p : Expr) : MetaM (Option Expr) := do
  if p.hasFVar || p.hasMVar then return none
  if let some proof ← kernelProof? p then return some proof
  if let some (_, proof) ← holdsBy? p then return some proof
  -- Both sides worked out in full: a proof of that is a proof of the statement, which Lean sees as the same.
  let some worked ← quietly (withCurrHeartbeats <| withTheReader Core.Context
      (fun c => { c with maxHeartbeats := decisionHeartbeats }) do return some (← reduce p)) | return none
  if worked == p then return none
  return (← holdsBy? worked).map (·.2)

/-- How many constructors deep a likely value may be. -/
def valueDepth : Nat := 2

/-- The first of each, then the second of each, and so on, so no constructor crowds out the others. -/
def inTurn (groups : Array (Array Expr)) : Array Expr := Id.run do
  let longest := groups.foldl (fun n g => max n g.size) 0
  let mut out := #[]
  for i in [0:longest] do
    for group in groups do
      if let some value := group[i]? then out := out.push value
  return out

/-- Rows of arguments for a constructor, one field at a time, so a field may depend on the ones before it. -/
partial def rowsFor (ctor : Expr) (values : Expr → MetaM (Array Expr)) (row : Array Expr := #[]) :
    MetaM (Array (Array Expr)) := do
  let .forallE _ domain _ _ ← whnf (← inferType (mkAppN ctor row)) | return #[row]
  let mut out := #[]
  for choice in (← values domain).extract 0 3 do
    if out.size ≥ maxValues then break
    out := out ++ (← rowsFor ctor values (row.push choice))
  return out

/-- Values of a type an edge case is likely to sit on: 0, 1, -1, the largest, the smallest, either side of each
limit written in the code, both truth values, the empty list and short lists, structures built from such values
(a field that is a condition gets its proof, or the row is dropped), and `Nat` and `Bool` for a type. -/
partial def likelyValues (limits : Array Nat) (type : Expr) (depth : Nat := valueDepth) : MetaM (Array Expr) := do
  let type ← whnfR type
  let mut out : Array Expr := #[]
  if let .sort level := type then
    if level.normalize == levelZero then return #[mkConst ``True, mkConst ``False]
    if level.normalize == levelOne then return #[mkConst ``Nat, mkConst ``Bool]
    return out
  if ← isProp type then return (← closedProof? type).toArray
  if type.isConstOf ``String then return #["a", "b", ""].map mkStrLit
  if let .forallE name domain range _ := type then
    if range.hasLooseBVars then return out
    let answers := (← likelyValues limits range depth).extract 0 3
    return answers.map fun answer => mkLambda name .default domain answer
  if (← ofNat? type 0).isSome then
    for field in ["maxValue", "minValue"] do
      if let some v ← named? type field then out := out.push v
    for n in likelyNats limits do
      if let some v ← ofNat? type n then out := out.push v
    try
      let one ← mkAppOptM ``OfNat.ofNat #[type, mkRawNatLit 1, none]
      out := out.push (← mkAppM ``Neg.neg #[one])
    catch _ => pure ()
    try
      let zero ← mkAppOptM ``OfNat.ofNat #[type, mkRawNatLit 0, none]
      let one ← mkAppOptM ``OfNat.ofNat #[type, mkRawNatLit 1, none]
      out := out.push (← mkAppM ``HSub.hSub #[zero, one])
    catch _ => pure ()
    return out
  let .const typeName levels := type.getAppFn | return out
  let some (.inductInfo info) := (← getEnv).find? typeName | return out
  let params := type.getAppArgs
  let mut groups : Array (Array Expr) := #[]
  for ctor in info.ctors do
    let ctorExpr := mkAppN (mkConst ctor levels) params[:info.numParams]
    if depth == 0 && (← inferType ctorExpr).isForall then continue
    let rows ← rowsFor ctorExpr fun field => likelyValues limits field (depth - 1)
    let values := rows.map fun row => mkAppN ctorExpr row
    groups := groups.push values
  return (inTurn groups).extract 0 (max maxValues info.ctors.length)

/-- Looks for one input that makes the statement false. `tried` counts the inputs. -/
partial def falseAt? (limits : Array Nat) (tried : IO.Ref Nat) (p : Expr) (input : Array String) :
    MetaM (Option (Array String)) := do
  let p ← instantiateMVars p
  let p ← if p.isForall then pure p else do
    let q ← whnfR p
    pure (if q.isForall then q else p)
  match p with
  | .forallE name type body binder =>
    if binder.isInstImplicit then
      let some inst ← quietly (do return some (← synthInstance type)) | return none
      falseAt? limits tried (body.instantiate1 inst) input
    else if ← isProp type then
      match ← closedProof? type with
      | some h => falseAt? limits tried (body.instantiate1 h) input
      | none => return none
    else
      for value in ← likelyValues limits type do
        if (← tried.get) ≥ maxInputs || (← outOfTime) then return none
        let shown := s!"{name} := {← ppExpr value}"
        if let some found ← falseAt? limits tried (body.instantiate1 value) (input.push shown) then
          return some found
      return none
  | _ =>
    tried.modify (· + 1)
    match ← closedProof? (mkNot p) with
    | some _ => return some input
    | none => return none

/-- Likely values first, then the proof search; neither is an answer by default [PROVER-OUTCOME]. -/
def decide (limits : Array Nat) (p : Expr) : MetaM Decision := do
  let tried ← IO.mkRef 0
  if let some input ← falseAt? limits tried (lowest p) #[] then
    return .falseAt (if input.isEmpty then "no input needed" else ", ".intercalate input.toList)
  if let some (how, _) ← holdsBy? p then return .holds how
  return .undecided s!"no input among {← tried.get} made it false and no tactic proved it"

def codeModuleOf (env : Environment) (name : Name) : Option Name := do
  let idx ← env.getModuleIdxFor? name
  env.header.moduleNames[idx.toNat]?

/-- The definitions of the code modules a statement names, in the order of their names. -/
def namedCode (env : Environment) (code : Array Name) (type : Expr) : Array Name :=
  let isCode (c : Name) : Bool :=
    !c.isInternal && !env.isProjectionFn c && !isInstanceCore env c &&
      (match env.find? c with | some (.defnInfo _) => true | _ => false) &&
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
    for v in (← likelyValues #[] type 1).extract 0 2 do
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
    for x in xs, i in [0:xs.size] do
      if ← isDefEq (← inferType x) result then
        out := out.push { label := s!"hands back argument {i + 1}", levels, value := ← mkLambdaFVars xs x }
    return out
  let mut differing : Array Useless := #[]
  for candidate in candidates do
    let same ← forallTelescope info.type fun xs _ => do
      mkForallFVars xs (← mkEq (mkAppN real xs) (candidate.value.beta xs))
    if (← falseAt? limits (← IO.mkRef 0) (lowest same) #[]).isSome then differing := differing.push candidate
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

inductive Verdict where
  | noticed | staysTrue | undecided | namesNoCode
  deriving BEq

def Verdict.text : Verdict → String
  | .noticed => "NOTICES USELESS CODE"
  | .staysTrue => "STAYS TRUE FOR USELESS CODE"
  | .undecided => "UNDECIDED"
  | .namesNoCode => "NAMES NO CODE"

def limitsOf (env : Environment) (statement : Expr) (names : Array Name) : Array Nat :=
  names.foldl (init := literalsOf statement) fun acc name =>
    match env.find? name with
    | some info => (info.value?.map literalsOf |>.getD #[]).foldl (fun a n => if a.contains n then a else a.push n) acc
    | none => acc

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
def writtenByLean : List String := ["injEq", "inj", "sizeOf_spec", "eq_def", "eq_unfold", "induct", "induct_unfolding", "fun_cases", "fun_cases_unfolding", "noConfusion", "ext", "ext_iff"]

/-- A fact Lean wrote by itself, not a theorem anybody stated: one of its names, under something that exists. -/
def generated (env : Environment) (name : Name) : Bool :=
  match name with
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

/-- The clock for the theorem being judged: when its time ends, and the token that stops the work. -/
abbrev Clock := IO.Ref (Option (Nat × IO.CancelToken))

/-- Stops whichever theorem has run past its time, until the run is over. -/
partial def watch (clock : Clock) (over : IO.Ref Bool) : IO Unit := do
  if ← over.get then return
  if let some (ends, token) ← clock.get then
    if (← IO.monoMsNow) ≥ ends then token.set
  IO.sleep 100
  watch clock over

/-- Catches everything, being stopped for time included, which Lean's own `try` lets through. -/
def catchAll {α : Type} (work : MetaM α) (handle : Exception → MetaM α) : MetaM α :=
  fun a b c d => tryCatch (work a b c d) fun problem => handle problem a b c d

/-- One theorem within its time. Running out of time, of steps or of depth is UNDECIDED, and the run goes on. -/
def judgeInTime (clock : Clock) (seconds : Nat) (code : Array Name) (thm : Name) : MetaM Verdict := do
  let token ← IO.CancelToken.new
  clock.set (some ((← IO.monoMsNow) + seconds * 1000, token))
  let verdict ← withTheReader Core.Context (fun c => { c with cancelTk? := some token }) <|
    catchAll (judge code thm) fun problem => do
      if problem.isInterrupt then IO.println s!"  UNDECIDED it took more than {seconds} seconds"
      else IO.println s!"  UNDECIDED the check stopped: {← problem.toMessageData.toString}"
      return .undecided
  clock.set none
  return verdict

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

def usage : String :=
  "usage: lean --run Crush.lean <proof module> <code module>[,<code module>...] [--theorems <file>] [--useless-only] [--seconds <n>] [--list]"

structure Options where
  list : Option String := none
  edits : Bool := true
  seconds : Nat := defaultSeconds
  names : Bool := false

def options : List String → Options → Option Options
  | [], o => some o
  | "--theorems" :: file :: rest, o => options rest { o with list := some file }
  | "--useless-only" :: rest, o => options rest { o with edits := false }
  | "--list" :: rest, o => options rest { o with names := true }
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
    let (code, _) ← ((report clock o.seconds code theorems o.list.isSome o.edits).run' {}).toIO context { env }
    return code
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
