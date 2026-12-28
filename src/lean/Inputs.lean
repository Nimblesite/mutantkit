import Lean
/-!
# Inputs that may make a statement false, and proofs that it holds [PROVER-EMPTY] [PROVER-UNDECIDED]

A statement is decided by an input that makes it false, confirmed by Lean's kernel, or by a proof that Lean's kernel
accepts. When neither is found it is undecided, and nothing is assumed either way. Nothing here names a project, a file
or a theorem.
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

/-- Steps that seeing whether two values are the same may take: past it the full search decides. -/
def defeqHeartbeats : Nat := 1000000

/-- Seconds one theorem may take unless `--seconds` says otherwise; past it the theorem is undecided. -/
def defaultSeconds : Nat := 60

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

/-- Lean's own count of steps that a second of `--seconds` stands for. A verdict must be the same on a slow machine and a
fast one, so work is measured in steps and only a runaway is stopped by the clock [PROVER-UNDECIDED]. -/
def stepsPerSecond : Nat := 20000000

/-- How many times longer than its seconds a theorem may run before the clock stops it. -/
def clockSlack : Nat := 6

/-- Where `inTime` keeps the step at which a theorem's budget ends. -/
def lastStep : Name := `mutantkit.lastStep

/-- Whether the budget of this theorem is used up. -/
def outOfTime : CoreM Bool := do
  if (← IO.getNumHeartbeats) ≥ (← getOptions).getNat lastStep (← IO.getNumHeartbeats).succ then return true
  match (← read).cancelTk? with
  | some token => token.isSet
  | none => pure false

/-- The universe names a statement still has. -/
def levelNames (p : Expr) : List Name := (collectLevelParams {} p).params.toList

/-- The statement in the lowest universes: an input that makes this false makes the statement false. -/
def lowest (p : Expr) : Expr :=
  let names := levelNames p
  p.instantiateLevelParams names (names.map fun _ => levelZero)

/-- The statement about numbers, where it is about any type at all: false there is false, and code that is wrong there is
wrong code. -/
partial def atNat (p : Expr) : Expr :=
  match p with
  | .forallE name type body info =>
    if type.isSort && type.sortLevel!.normalize == levelOne then atNat (body.instantiate1 (mkConst ``Nat))
    else .forallE name type (atNat body) info
  | _ => p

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
    ("cases and omega", ← `(tactic| (intros; (repeat' split) <;> first | rfl | omega | (simp_all; done)))),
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

/-- What a structure's own declaration gives the next field when nobody writes it, for these fields before it. -/
def writtenDefault? (ctor : Expr) (row : Array Expr) : MetaM (Option Expr) := quietly do
  let .const (.str parent _) levels := ctor.getAppFn | return none
  let env ← getEnv
  unless isStructure env parent do return none
  let fields := getStructureFields env parent
  let some field := fields[row.size]? | return none
  let some default := getDefaultFnForField? env parent field | return none
  let before (name : Name) : MetaM (Option Expr) := pure ((fields.idxOf? name).bind (row[·]?))
  return (← instantiateStructDefaultValueFn? default (some levels) ctor.getAppArgs before).map (·.2)

/-- Rows of arguments for a constructor, one field at a time, so a field may depend on the ones before it. A field
whose declaration writes what it is by default gets that: its type often says it follows from the others. -/
partial def rowsFor (ctor : Expr) (values : Expr → MetaM (Array Expr)) (row : Array Expr := #[]) :
    MetaM (Array (Array Expr)) := do
  let .forallE _ domain _ _ ← whnf (← inferType (mkAppN ctor row)) | return #[row]
  let mut out := #[]
  let choices ← match ← writtenDefault? ctor row with
    | some written => pure #[written]
    | none => values domain
  for choice in choices.extract 0 3 do
    if out.size ≥ maxValues then break
    out := out ++ (← rowsFor ctor values (row.push choice))
  return out

/-- Values of a type an edge case is likely to sit on: 0, 1, -1, the largest, the smallest, either side of each
limit written in the code, both truth values, the empty list and short lists, structures built from such values
(a field that is a condition gets its proof, or the row is dropped), functions that answer such a value or hand
their argument back, a quotient of such values, and `Nat` and `Bool` for a type. -/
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
    let same := answers.map fun answer => mkLambda name .default domain answer
    -- A function that answers the same for everything hides which argument it was given.
    let back := mkLambda name .default domain (.bvar 0)
    return if ← isDefEq domain range then (same.extract 0 1).push back ++ same.extract 1 2 else same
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
  if typeName == ``Quot then
    return (← likelyValues limits type.appFn!.appArg! depth).map (mkApp3 (mkConst ``Quot.mk levels) type.appFn!.appArg! type.appArg!)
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

/-- Whether Lean sees two values as the same by working them out: no input here shows a difference, and none is searched for. -/
def plainlySame (a b : Expr) : MetaM Bool := do
  let same : MetaM (Option Bool) := withCurrHeartbeats <| withTheReader Core.Context
    (fun c => { c with maxHeartbeats := defeqHeartbeats }) <| withoutModifyingMCtx do return some (← isDefEq a b)
  return (← quietly same).getD false

/-- How many functions and constructors deep two values are compared. -/
def looks : Nat := 3

/-- Two values that Lean cannot compare whole are different when one answer or one part of theirs is, or when different
constructors made them: where. Equal values have equal answers and equal parts, and no two constructors make the same
value, so a proof that Lean's kernel accepts for the parts settles it. -/
partial def differAt? (limits : Array Nat) (type a b : Expr) : Nat → MetaM (Option String)
  | 0 => return none
  | left + 1 => do
    if (← outOfTime) || (← plainlySame a b) then return none
    match ← whnf type with
    | .forallE _ domain range _ =>
      if ← isProp domain then return none
      for value in ← likelyValues limits domain do
        if let some deeper ← differAt? limits (range.instantiate1 value) (.app a value) (.app b value) left then
          return some s!" at {← ppExpr value}{deeper}"
      return none
    | _ =>
      let (one, other) := (← whnf a, ← whnf b)
      let env ← getEnv
      let some (first, firstArgs) := built? env one | return ← settled a b
      let some (second, secondArgs) := built? env other | return ← settled a b
      if first.name != second.name then return some s!", {first.name} beside {second.name}"
      for (x, y) in (firstArgs.zip secondArgs).extract first.numParams firstArgs.size do
        let fieldType ← inferType x
        if (← isProp fieldType) || !(← isDefEq fieldType (← inferType y)) then continue
        if let some deeper ← differAt? limits fieldType x y left then return some s!" in {first.name}{deeper}"
      return none
where
  settled (a b : Expr) : MetaM (Option String) := do
    return (← closedProof? (mkNot (← mkEq a b))).map fun _ => ""
  built? (env : Environment) (value : Expr) : Option (ConstructorVal × Array Expr) :=
    match value.getAppFn with
    | .const name _ => match env.find? name with
      | some (.ctorInfo info) => some (info, value.getAppArgs)
      | _ => none
    | _ => none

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
    if let some (_, a, b) := p.eq? then if ← plainlySame a b then return none
    if let some _ ← closedProof? (mkNot p) then return some input
    let some (type, a, b) := p.eq? | return none
    return (← differAt? limits type a b looks).map fun place => input.push s!"seen{place}"

/-- Likely values first, then the proof search; neither is an answer by default [PROVER-OUTCOME]. -/
def decide (limits : Array Nat) (p : Expr) : MetaM Decision := do
  let tried ← IO.mkRef 0
  if let some input ← falseAt? limits tried (lowest p) #[] then
    return .falseAt (if input.isEmpty then "no input needed" else ", ".intercalate input.toList)
  if let some (how, _) ← holdsBy? p then return .holds how
  return .undecided s!"no input among {← tried.get} made it false and no tactic proved it"

/-- What `p` assumes, with nothing left to show: a proof of this says that no input ever meets the assumptions. A theorem
that sets out to show just that, by ending in `False`, has nothing to answer for. -/
def assumptionsFail (p : Expr) : MetaM (Option Expr) :=
  forallTelescope p fun xs shown => do
    if (← whnfR shown).isFalse || !(← xs.anyM fun x => do isProp (← inferType x)) then return none
    return some (← mkForallFVars xs (mkConst ``False))

def limitsOf (env : Environment) (statement : Expr) (names : Array Name) : Array Nat :=
  names.foldl (init := literalsOf statement) fun acc name =>
    match env.find? name with
    | some info => (info.value?.map literalsOf |>.getD #[]).foldl (fun a n => if a.contains n then a else a.push n) acc
    | none => acc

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

/-- `work` within its time, or `otherwise` when it runs out of time, of steps or of depth: `problem` says so. -/
def inTime {α : Type} (clock : Clock) (seconds : Nat) (otherwise : α) (work : MetaM α)
    (problem : Exception → MetaM Unit := fun _ => pure ()) : MetaM α := do
  let token ← IO.CancelToken.new
  clock.set (some ((← IO.monoMsNow) + seconds * clockSlack * 1000, token))
  let last := (← IO.getNumHeartbeats) + seconds * stepsPerSecond
  let found ← withTheReader Core.Context (fun c => { c with cancelTk? := some token, options := c.options.setNat lastStep last }) <|
    catchAll work fun why => do problem why; return otherwise
  clock.set none
  return found

end MutantKit.Useless
