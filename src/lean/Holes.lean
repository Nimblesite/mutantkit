import Sampling
/-! [PROVER-HOLES] Which inputs a theorem says nothing about, without saying so.

`(n < 9 ∧ n ≤ capped n) ↔ n < 9` and `(9 - n) * n ≤ (9 - n) * capped n` hold for every `n` and tell nothing about 10. No list of
such shapes is ever complete, so this one asks what the theorem does. It picks numbers of every size, from the statement itself, so
that nobody can write a theorem around them. For each one, and for each input of a function that the theorem runs on any input, it
lets the function give a wrong answer there and nowhere else. If the assumptions that the theorem lists hold, and no wrong
answer makes it false, then it has a hole there.

  LEAN_PATH=<shipped modules>:<Sampling.olean> lean --run Holes.lean <proof module> <file of the auditor's answers>
asks it of each theorem but the private ones, which claim nothing by themselves, and prints `answer<TAB>theorem<TAB>definition<TAB>why` for each definition that a theorem names itself, where answer is
  holds       a wrong answer at any of the numbers makes it false, or the listed assumptions rule that number out
  hole        it stays true at one of them
  elsewhere   it runs the definition on no free input, or its runs together leave some input out: a number that nobody chose,
              a pair of inputs that are not equal, one constructor of a type
  undecided   Lean cannot work it out
  loose       at one of the numbers it takes what the code answers for another input. `others`, a field more, are the theorems that don't -/

open Lean Meta

namespace Holes

/-- The sizes of the numbers tried: the least and the greatest of each. The last ones are for types with a sign. -/
def sizes : List (Int × Int) :=
  [(10, 99), (100, 999), (1000, 99999), (1000000, 2147483647), (1099511627776, 4611686018427387903), (-999, -10), (-4611686018427387903, -1099511627776)]

/-- How many ways of choosing the other inputs are tried for one number, and how many of those that the assumptions allow. -/
def tries : Nat := 400
def allowed : Nat := 40

/-- How many wrong answers are tried for one number, and after how many the search ends when Lean has worked out nothing. A claim
about trees has to be compiled for each, which takes a hundred times as long. -/
def answersTried (compiled : Bool) : Nat := if compiled then 40 else 4000
def patience (compiled : Bool) : Nat := if compiled then 6 else 12

/-- How long one definition may take, in milliseconds. A search that is cut short shows nothing, so its answer is `undecided`. -/
def longest : Nat := 60000

/-- What the other inputs get, beside the number itself and its neighbour. -/
def others : List Int := [0, 1, 2, 3, 64, 5, -1, 100, 9223372036854775807, -9223372036854775808]

/-- One number of each size, a different one for each statement. -/
def points (seed : Nat) (signed : Bool) : List Int :=
  (if signed then sizes else sizes.filter (·.1 > 0)).zipIdx.map fun ((least, greatest), i) =>
    least + Int.ofNat ((Breaks.mixed seed (2 * i) * 4294967296 + Breaks.mixed seed (2 * i + 1)) % (greatest - least + 1).toNat)

/-- The claims of a statement: each part of an `∧` with everything assumed for it, and each definition of the proof files in the
place of its name when it leads to `code`. -/
partial def claims (expands : Name → Bool) (statement : Expr) : MetaM (List Expr) := forallTelescope statement fun inputs claim => do
  if claim.isAppOfArity ``And 2 then
    let parts := (← claims expands claim.appFn!.appArg!) ++ (← claims expands claim.appArg!)
    return ← parts.mapM (mkForallFVars inputs ·)
  if claim.getAppFn.constName?.any expands then
    if let some opened ← delta? claim then return ← (← claims expands opened.headBeta).mapM (mkForallFVars inputs ·)
  return [← mkForallFVars inputs claim]

/-- The places of `type` that take one number or one other value each, by their types. A record has one for each field. -/
partial def slots (type : Expr) : MetaM (List Expr) := do
  let some (_, fields) ← Breaks.recordOf type | return [type]
  return (← fields.toList.mapM slots).flatten

/-- Whether values of this type are numbers or flags. The others are sampled. -/
def isNumber (type : Expr) : Bool :=
  [``Nat, ``Int, ``Int64, ``UInt64, ``UInt32, ``BitVec, ``Bool, ``Float].any (type.getAppFn.isConstOf ·)

def hasSign (type : Expr) : Bool := [``Int, ``Int64, ``BitVec, ``Float].any (type.getAppFn.isConstOf ·)

/-- The value of `type` whose places get `numbers`, and the numbers left. -/
partial def value (type : Expr) (numbers : List Int) : MetaM (Expr × List Int) := do
  if let some (made, fields) ← Breaks.recordOf type then
    let (values, numbers) ← fields.foldlM (init := (#[], numbers)) fun (values, numbers) field => do
      let (one, numbers) ← value field numbers
      return (values.push one, numbers)
    return (mkAppN (mkConst made) values, numbers)
  let number :: numbers := numbers | throwError "too few numbers"
  Breaks.sampleOwn type
  if isNumber type then return (← mkAppOptM ``Breaks.Sampled.near #[some type, none, some (toExpr number)], numbers)
  return (← mkAppOptM ``Breaks.Sampled.pick #[some type, none, some (toExpr number.natAbs)], numbers)

/-- `e` with `answer` in the place of every run of `code` on `arguments`, from the inside out: what `e` is when the function is wrong
for these arguments and right for all others. -/
partial def wrongAt (env : Environment) (code : Name) (arguments : Array Expr) (answer e : Expr) : Expr :=
  if (e.find? (·.isConstOf code)).isNone then e
  else e.replace fun part => do
    guard (part.isAppOfArity code arguments.size && !part.hasLooseBVars)
    let given := part.getAppArgs.map (wrongAt env code arguments answer)
    let same := (given.zip arguments).all fun (one, other) =>
      one == other || (Kernel.isDefEq env {} one other).toOption == some true
    return if same then answer else mkAppN part.getAppFn given

/-- Whether `e` contains an application of `code` inside the arguments of another application of `code`. -/
def hasNestedCode (code : Name) (arity : Nat) (e : Expr) : Bool :=
  (e.find? fun part =>
    part.isAppOfArity code arity &&
    part.getAppArgs.any fun arg => (arg.find? (·.isConstOf code)).isSome).isSome

/-- How much Lean may do for one claim, in small allocations. A list of 10^18 cells ends no run. -/
def effort : USize := 200000

/-- Evaluates a closed `Bool` decision term in Lean's kernel on a fresh thread so each claim has the exact `effort` budget. -/
def evalKernelBool (env : Kernel.Environment) (test : Expr) : Option Bool :=
  -- With the claim on the left, the kernel works it out before it compares.
  let isTrue := fun (one : Expr) => env.addDeclCore effort (.thmDecl { name := `Holes.answer, levelParams := [], type := mkApp3 (mkConst ``Eq [1]) (mkConst ``Bool) one (mkConst ``Bool.true), value := mkApp2 (mkConst ``Eq.refl [1]) (mkConst ``Bool) one }) none
  let said := Task.spawn (prio := .dedicated) fun _ => match isTrue test with
    | .ok _ => some true
    | .error (.declTypeMismatch ..) => if (isTrue (mkApp (mkConst ``Bool.not) test)).toOption.isSome then some false else none
    | _ => none
  said.get

/-- What Lean works out of a claim without inputs: whether it holds. The kernel adds up its effort for each thread and never starts
again, so each claim gets a thread of its own. On a shared one, every claim after the first few thousand would be undecided. -/
unsafe def holds (compiled : Bool) (claim : Expr) : MetaM (Option Bool) := do
  let some test ← observing? (mkDecide claim) | return none
  if compiled then return ← observing? (evalExpr Bool (mkConst ``Bool) test (safety := .unsafe))
  return evalKernelBool (← getEnv).toKernelEnv test

/-- What one wrong answer shows. -/
inductive Seen where
  /-- The claim is false, though all it assumes holds. -/
  | caught
  /-- The claim never runs the function there. -/
  | unreached
  /-- The claim lists an assumption that does not hold. -/
  | ruledOut
  | unknown
  /-- The claim stays true, and all it assumes holds. -/
  | open
  deriving BEq, Ord

/-- The worse one for the theorem. -/
def Seen.or (one other : Seen) : Seen := if (compare one other).isLT then other else one

unsafe def says (compiled : Bool) (assumed : List Expr) (claim : Expr) : MetaM Seen := do
  for one in assumed do
    match ← holds compiled one with
    | some true => pure ()
    | some false => return .ruledOut
    | none => return .unknown
  let (least, _, out) ← (Breaks.atLeast #[] (mkNatLit 7) claim).run (0, 0)
  match ← holds compiled least with
  | some false => return .caught
  | some true => return if out == 0 then .open else .unknown
  | none => return .unknown

/-- Everything of `type` in the claim that holds no variable, and the numbers written there. -/
def inClaim (type claim : Expr) : MetaM (List Expr × List Int) := do
  let wantNat := type.isConstOf ``Nat
  let wantStr := type.isConstOf ``String
  let wantSort := type.isSort
  let found ← IO.mkRef ([], [])
  Meta.forEachExpr' claim fun part => do
    if let .lit (.natVal n) := part then
      found.modify fun (parts, numbers) => (parts, Int.ofNat n :: numbers)
      if !wantNat then return true
    else if let .lit (.strVal _) := part then
      if !wantStr then return true
    else if part.isSort && !wantSort then
      return true
    if !part.hasFVar && (← observing? (inferType part)) == some type then
      found.modify fun (parts, numbers) => (part :: parts, numbers)
    return true
  let (parts, numbers) ← found.get
  return (parts.eraseDups.take 16, numbers.eraseDups.take 8)

/-- `right` with one of its parts changed: the next number, another number of `numbers`, or the other flag. -/
partial def nearby (right : Expr) (numbers : List Int) : MetaM (List Expr) := do
  let type ← whnfR (← inferType right)
  if let some (made, fields) ← Breaks.recordOf type then
    let parts := fields.mapIdx fun i _ => Expr.proj type.constName! i right
    let changed ← parts.toList.zipIdx.mapM fun (part, i) => return (← nearby part numbers).map fun one => mkAppN (mkConst made) (parts.set! i one)
    return changed.flatten
  if type.isAppOfArity ``Prod 2 then
    let (first, second) := (← mkAppM ``Prod.fst #[right], ← mkAppM ``Prod.snd #[right])
    let firsts ← (← nearby first numbers).mapM fun one => mkAppM ``Prod.mk #[one, second]
    return firsts ++ (← (← nearby second numbers).mapM fun one => mkAppM ``Prod.mk #[first, one])
  if type.isConstOf ``Bool then return [← mkAppM ``Bool.not #[right]]
  unless isNumber type do return []
  let near := fun (n : Int) => observing? (mkAppOptM ``Breaks.Sampled.near #[some type, none, some (toExpr n)])
  let next ← (← near 1).bindM fun one => observing? (mkAppM ``HAdd.hAdd #[right, one])
  return next.toList ++ (← numbers.filterMapM near)

/-- Fast definitional-inequality test against `right`, avoiding redundant WHNF of `right` and
    skipping function-field comparison whenever a scalar record field already distinguishes them
    or when all other fields are literally projections of `right`. -/
def differsFrom (env : Environment) (typeR right : Expr) (point : Int) (recInfo? : Option (Name × Array Expr))
    (rightWhnfRef : IO.Ref (Option Expr)) (rightFields : Array (Option Expr))
    (rightArgsRef : IO.Ref (Option (Array Expr))) (one : Expr) : IO Bool := do
  if one == right then return false
  if let some (made, fields) := recInfo? then
    let typeName := typeR.constName!
    -- Fast path A: `nearby` record where only one field changed and all others are `Expr.proj typeName j right`.
    if one.isAppOfArity made fields.size then
      let args := one.getAppArgs
      let mut changedIdx : Option Nat := none
      let mut multiChanged := false
      for i in [0:fields.size] do
        let expectedProj := Expr.proj typeName i right
        if args[i]! != expectedProj then
          if changedIdx.isSome then multiChanged := true
          else changedIdx := some i
      if !multiChanged then
        match changedIdx with
        | none => return false
        | some i =>
          if let some rf := rightFields[i]! then
            return (Kernel.isDefEq env {} args[i]! rf).toOption != some true
    -- Fast path B: check every scalar field first; a single mismatch proves `one ≠ right` without touching function fields.
    let mut scalarEq := Array.replicate fields.size false
    for i in [0:fields.size] do
      if let some rf := rightFields[i]! then
        let oneField := if one.isAppOfArity made fields.size then one.getAppArgs[i]! else Expr.proj typeName i one
        match (Kernel.isDefEq env {} oneField rf).toOption with
        | some false => return true
        | some true => scalarEq := scalarEq.set! i true
        | none => pure ()
    -- Fast path C: compare record fields component-wise on WHNF constructors, short-circuiting syntactic equality
    -- and probing function fields on concrete inputs before full higher-order `isDefEq`.
    let rightWhnf ← match ← rightWhnfRef.get with
      | some w => pure w
      | none =>
        let w := (Kernel.whnf env {} right).toOption.getD right
        rightWhnfRef.set (some w)
        pure w
    let rightArgs? ← match ← rightArgsRef.get with
      | some a => pure (some a)
      | none =>
        if rightWhnf.isAppOfArity made fields.size then
          let a := rightWhnf.getAppArgs.map fun arg => (Kernel.whnf env {} arg).toOption.getD arg
          rightArgsRef.set (some a)
          pure (some a)
        else pure none
    if let some rArgs := rightArgs? then
      let oneWhnf := (Kernel.whnf env {} one).toOption.getD one
      if oneWhnf.isAppOfArity made fields.size then
        let oArgs := oneWhnf.getAppArgs
        let mut allEq := true
        for i in [0:fields.size] do
          if scalarEq[i]! then continue
          let oa := (Kernel.whnf env {} oArgs[i]!).toOption.getD oArgs[i]!
          let ra := rArgs[i]!
          if oa == ra then continue
          -- If a field is a function from Int64, check at concrete sample points first:
          -- differing outputs immediately prove definitional inequality without reducing under a lambda binder.
          if fields[i]!.isForall && fields[i]!.bindingDomain!.isConstOf ``Int64 then
            let mut fnDiff := false
            for probe in ([0, 1, Int64.ofInt point, Int64.ofInt (point % 1000)] : List Int64) do
              let pv := toExpr probe
              if (Kernel.isDefEq env {} (mkApp oa pv) (mkApp ra pv)).toOption == some false then
                fnDiff := true
                break
            if fnDiff then return true
          if (Kernel.isDefEq env {} oa ra).toOption != some true then
            allEq := false
            break
        return !allEq
  let rightWhnf ← match ← rightWhnfRef.get with
    | some w => pure w
    | none =>
      let w := (Kernel.whnf env {} right).toOption.getD right
      rightWhnfRef.set (some w)
      pure w
  return (Kernel.isDefEq env {} one rightWhnf).toOption != some true

/-- Candidate wrong answers where `right` is the right one, paired with a fast definitional-inequality predicate
    so callers can evaluate cheap checks before incurring higher-order `Kernel.isDefEq`. -/
def wrongAnswerCandidates (right claim : Expr) (point : Int) : MetaM (List Expr × (Expr → IO Bool)) := do
  let type ← inferType right
  let typeR ← whnfR type
  if typeR.isConstOf ``Bool then return ([← mkAppM ``Bool.not #[right]], fun _ => pure true)
  Breaks.sampleOwn type
  let env ← getEnv
  let (there, numbers) ← inClaim type claim
  let near ← nearby right ([9223372036854775807, -9223372036854775808, 0, 1, -1, 2, point] ++ numbers)
  let picks ← (List.range 12).filterMapM fun i => observing? (mkAppOptM ``Breaks.Sampled.pick #[some type, none, some (mkNatLit (Breaks.mixed point.natAbs i))])
  let recInfo? ← Breaks.recordOf typeR
  let rightFields : Array (Option Expr) := match recInfo? with
    | some (_, fields) =>
      let typeName := typeR.constName!
      fields.mapIdx fun i fty =>
        if isNumber fty then
          let p := Expr.proj typeName i right
          some ((Kernel.whnf env {} p).toOption.getD p)
        else none
    | none => #[]
  let rightWhnfRef ← IO.mkRef none
  let rightArgsRef ← IO.mkRef none
  let unique := (near ++ there ++ picks).eraseDups
  let check := differsFrom env typeR right point recInfo? rightWhnfRef rightFields rightArgsRef
  return (unique, check)

/-- One place of one input of a function that a claim runs. -/
structure Target where
  claim : Expr
  /-- What the function gets, each as a function of the values that the claim takes. -/
  run : Array Expr
  parameter : Nat
  /-- The value of the claim that is this input. Nothing when the claim works the input out from its values. -/
  same : Option Nat
  slot : Nat
  type : Expr
  deriving Inhabited

/-- The type of the place itself: that of a field, where the input is a record. -/
def Target.slotType (target : Target) : MetaM Expr := return (← slots target.type)[target.slot]?.getD target.type

/-- What a claim takes: its values, its assumptions, and the rest. Nothing when the rest speaks of a proof. -/
def opened (claim : Expr) (action : Array Expr → List Expr → Expr → MetaM α) : MetaM (Option α) :=
  forallTelescope claim fun inputs rest => do
    let proofs ← inputs.filterM fun input => do isProp (← inferType input)
    let values := inputs.filter (!proofs.contains ·)
    let assumed ← proofs.toList.mapM (inferType ·)
    if (rest :: assumed).any (·.hasAnyFVar fun id => proofs.any (·.fvarId! == id)) then return none
    some <$> action values assumed rest

/-- The places of one run of `code`. A constant is no place: anybody sees that the claim speaks of nothing else. The width of a word
is none either, nor is what other shipped code answers: the function gets nothing else from there. -/
def places (ships : Name → Bool) (claim : Expr) (values run : Array Expr) : MetaM (List Target) := do
  let run' ← run.mapM (mkLambdaFVars values ·)
  let found ← run.toList.zipIdx.mapM fun (one, parameter) => do
    let type ← inferType one
    if !one.hasFVar || one.getAppFn.constName?.any ships || (← isSort type) then return []
    if ← Breaks.isWidth values ((values.idxOf? one).getD values.size) then return []
    if let some i := values.idxOf? one then
      return (← slots type).zipIdx.map fun (type, slot) => ({ claim, run := run', parameter, same := some i, slot, type } : Target)
    return if !type.isConstOf ``Bool then [{ claim, run := run', parameter, same := none, slot := 0, type }] else []
  return found.flatten
where isSort (type : Expr) : MetaM Bool := return (← whnfR type).isSort

/-- How many inputs a function takes. Its type may have a name of its own, `abbrev Rule := Int64 → Nat`. -/
def arityOf (code : Name) : MetaM Nat := do forallTelescopeReducing (← getConstInfo code).type fun inputs _ => return inputs.size

def targets (ships : Name → Bool) (code : Name) (claim : Expr) : MetaM (List Target) := do
  let arity ← arityOf code
  let found ← opened claim fun values assumed rest => do
    let runs ← IO.mkRef []
    for part in rest :: assumed do
      Meta.forEachExpr' part fun one => do
        if arity > 0 && one.isAppOfArity code arity && !one.hasAnyFVar (fun id => !values.any (·.fvarId! == id)) then runs.modify (one.getAppArgs :: ·)
        return true
    (← runs.get).eraseDups.flatMapM fun run => places ships claim values run
  return found.getD []

/-- What the other places get in try number `at_`: the point itself, all the same, then mixtures, every second one of only the
point and one other number, since most assumptions want numbers that agree. -/
def other (point : Int) (at_ place : Nat) (more : List Int := []) : Int :=
  let others := if more.isEmpty then others else others.take 5 ++ more
  if at_ == 0 then point else if at_ < 4 then others[at_ - 1]!
  else if at_ % 2 == 0 then [point, others[at_ / 2 % others.length]!][Breaks.mixed at_ place / 65536 % 2]!
  else ([point, point + 1] ++ others)[Breaks.mixed at_ place / 65536 % (others.length + 2)]!

/-- The values of a claim in try number `at_`, with `point` at the place of the target, or in one of the values it is worked out
from. A width is one that programs have. -/
def chosen (target : Target) (values : Array Expr) (point : Int) (at_ : Nat) (more : List Int := []) : MetaM (Array Expr) := do
  let from_ := (List.range values.size).filter fun i => (target.run[target.parameter]!.beta values).containsFVar values[i]!.fvarId!
  let mut found := #[]
  for (one, i) in values.zipIdx do
    let type := (← inferType one).replaceFVars (values.extract 0 found.size) found
    if ← Breaks.isWidth values i then found := found.push (mkNatLit (Breaks.width at_)); continue
    let there := fun slot => match target.same with
      | some at_ => at_ == i && slot == target.slot
      | none => from_[at_ % from_.length]? == some i
    let numbers := (← slots type).zipIdx.map fun (_, slot) =>
      if there slot then point else other (if target.same.isSome then point else 1) at_ (16 * i + slot) more
    found := found.push (← value type numbers).1
  return found

/-- The number that `one` holds, as an `Int`. -/
def asInt (one type : Expr) : MetaM Expr := do
  match type.getAppFn.constName? with
  | some ``Int => return one
  | some ``Nat => mkAppM ``Int.ofNat #[one]
  | some ``UInt64 => mkAppM ``Int.ofNat #[← mkAppM ``UInt64.toNat #[one]]
  | some ``UInt32 => mkAppM ``Int.ofNat #[← mkAppM ``UInt32.toNat #[one]]
  | some ``Int64 => mkAppM ``Int64.toInt #[one]
  | some ``BitVec => mkAppM ``BitVec.toInt #[one]
  | _ => throwError "no number"

/-- Whether an input that the claim works out is a number of the size of `point`. -/
unsafe def reaches (target : Target) (numbers : Array Expr) (point : Int) : MetaM Bool := do
  if target.same.isSome then return true
  let some (least, greatest) := sizes.find? fun (least, greatest) => least ≤ point && point ≤ greatest | return true
  let some there ← observing? do asInt (target.run[target.parameter]!.beta numbers) target.type | return true
  let inside ← mkAppM ``And #[← mkAppM ``LE.le #[toExpr least, there], ← mkAppM ``LE.le #[there, toExpr greatest]]
  return (← holds false inside) == some true

/-- Whether an assumption about the target's value alone does not hold there. Then no choice of the other inputs helps, and trying
them all takes seconds. -/
unsafe def neverThere (target : Target) (values : Array Expr) (assumed : List Expr) (point : Int) : MetaM Bool := do
  let some at_ := target.same | return false
  let some one := values[at_]? | return false
  let (there, _) ← value (← inferType one) [point]
  let alone := (assumed.flatMap parts).filter fun part => part.containsFVar one.fvarId! && !part.hasAnyFVar (· != one.fvarId!)
  alone.anyM fun part => return (← holds false (part.replaceFVar one there)) == some false
where parts (e : Expr) : List Expr := if e.isAppOfArity ``And 2 then parts e.appFn!.appArg! ++ parts e.appArg! else [e]

/-- Evaluate `says` using cached results for unchanged assumptions and an optional pre-synthesized
    `Decidable` template for `putRest`. -/
unsafe def saysFast (compiled : Bool) (code : Name) (run : Array Expr)
    (putAssumed : Array (Bool × Expr × Option Bool))
    (restTemplate : Option (Expr × Expr)) (putRest answer : Expr) : MetaM Seen := do
  let env ← getEnv
  for (unchanged, pOne, cached) in putAssumed do
    let res ← if unchanged then pure cached else holds compiled (wrongAt env code run answer pOne)
    match res with
    | some true => pure ()
    | some false => return .ruledOut
    | none => return .unknown
  if let some (holeVar, decBody) := restTemplate then
    let test := decBody.replaceFVar holeVar answer
    let res ← if compiled then observing? (evalExpr Bool (mkConst ``Bool) test (safety := .unsafe))
      else pure (evalKernelBool env.toKernelEnv test)
    return match res with
      | some false => .caught
      | some true => .open
      | none => .unknown
  let claim := wrongAt env code run answer putRest
  let (least, _, out) ← (Breaks.atLeast #[] (mkNatLit 7) claim).run (0, 0)
  match ← holds compiled least with
  | some false => return .caught
  | some true => return if out == 0 then .open else .unknown
  | none => return .unknown

/-- Compiles a batch of `Bool` decision terms into `List (Unit → Bool)` thunks in one compiler call
    so compiled (`overTrees`) checks compile once per try instead of once per wrong answer. -/
unsafe def evalCompiledBatch (tests : List Expr) : MetaM (Option (List (Unit → Bool))) := do
  if tests.isEmpty then return some []
  let thunkTy := Expr.forallE `_ (mkConst ``Unit) (mkConst ``Bool) .default
  let listTy := mkApp (mkConst ``List [0]) thunkTy
  let thunks := tests.map fun t => Expr.lam `_ (mkConst ``Unit) t .default
  let listExpr ← mkListLit thunkTy thunks
  observing? (evalExpr (List (Unit → Bool)) listTy listExpr (safety := .unsafe))

/-- What the target shows at `point`: whether some wrong answer there makes its claim false. Nothing Lean can work out in the first
tries ends the search. -/
unsafe def seen (compiled : Bool) (code : Name) (target : Target) (point : Int) (stop : Nat) : MetaM Seen := do
  let found ← opened target.claim fun values assumed rest => do
    let speaksOf := fun (one : Expr) => (one.find? (·.isConstOf code)).isSome
    if isNumber target.type && target.slot == 0 then
      if (← observing? (neverThere target values (assumed.filter (!speaksOf ·)) point)) == some true then return .ruledOut
    let mut worst := none
    let mut tried := 0
    let mut answered := 0
    let assumedFlags := assumed.toArray.map fun one => (one, !speaksOf one)
    for at_ in List.range tries do
      if tried ≥ allowed || answered ≥ answersTried compiled || (answered ≥ patience compiled && worst == some .unknown) then break
      -- Keep Meta caches bounded across tries so long searches never leak gigabytes of Expr caches.
      if at_ % 4 == 3 then Meta.resetCache
      let numbers ← chosen target values point at_
      if (← IO.monoMsNow) > stop then return .unknown
      unless ← reaches target numbers point do continue
      let put := fun (e : Expr) => (e.replaceFVars values numbers).headBeta
      let mut ruledOut := false
      let mut putAssumed : Array (Bool × Expr × Option Bool) := Array.mkEmpty assumedFlags.size
      let mut allAssumedTrue := true
      for (one, noCode) in assumedFlags do
        let pOne := put one
        if noCode then
          let r ← holds compiled pOne
          if r == some false then
            ruledOut := true
            break
          if r != some true then allAssumedTrue := false
          let unchanged := (pOne.find? (·.isConstOf code)).isNone
          putAssumed := putAssumed.push (unchanged, pOne, r)
        else
          allAssumedTrue := false
          putAssumed := putAssumed.push (false, pOne, none)
      if ruledOut then worst := worst.or (some .ruledOut); continue
      tried := tried + 1
      let run := target.run.map (·.beta numbers)
      let putRest := put rest
      let right := mkAppN (← mkConstWithLevelParams code) run
      let (candidates, differsCheck) ← wrongAnswerCandidates right putRest point
      let env ← getEnv
      -- Synthesize `Decidable` once for `putRest` with `code run` abstracted to a free variable
      -- (whenever `putRest` has no nested `code` inside `code`'s arguments and `atLeast` leaves no open quantifier).
      let retType ← inferType right
      let tryTemplate : MetaM (Option (Expr × Expr)) := do
        if hasNestedCode code run.size putRest then return none
        withLocalDeclD `hole retType fun holeVar => do
          let templated := wrongAt env code run holeVar putRest
          let (least, _, out) ← (Breaks.atLeast #[] (mkNatLit 7) templated).run (0, 0)
          if out != 0 then return none
          let some decBody ← observing? (mkDecide least) | return none
          return some (holeVar, decBody)
      let restTemplate ← tryTemplate
      -- Fast batched compilation path for `compiled = true` (trees) when all assumptions already hold.
      if compiled && allAssumedTrue then
        if let some (holeVar, decBody) := restTemplate then
          let answers ← candidates.filterM fun one => (differsCheck one : IO Bool)
          let budget := answersTried compiled - answered
          let batch := answers.take budget
          let tests := batch.map fun answer => decBody.replaceFVar holeVar answer
          if let some thunks ← evalCompiledBatch tests then
            let mut batchCaught := false
            let mut timedOut := false
            for thunk in thunks do
              if (← IO.monoMsNow) > stop then timedOut := true; break
              let now : Seen := if thunk () then .open else .caught
              if now == .caught then batchCaught := true; break
              worst := some ((worst.getD .ruledOut).or now)
              answered := answered + 1
              if answered ≥ answersTried compiled then break
            if timedOut then return .unknown
            if batchCaught then return .caught
            continue
      if !compiled && answered + candidates.length < answersTried false then
        -- When the budget cannot be exhausted within this try, run cheap `saysFast` before
        -- potentially expensive higher-order `differsCheck`, verifying `differsCheck` before
        -- accepting `.caught` or updating `worst`.
        let mut deferred : Array (Expr × Seen) := #[]
        let mut caughtNow := false
        for answer in candidates do
          if (← IO.monoMsNow) > stop then return .unknown
          if answer == right then continue
          let now ← saysFast false code run putAssumed restTemplate putRest answer
          if now == .caught then
            if ← (differsCheck answer : IO Bool) then
              caughtNow := true
              break
          else
            deferred := deferred.push (answer, now)
        if caughtNow then return .caught
        let maxPerTry := candidates.length + 16
        for (answer, now) in deferred do
          if (← IO.monoMsNow) > stop then return .unknown
          if worst == some .open && answered + (allowed - tried + 1) * maxPerTry < answersTried false then
            break
          if ← (differsCheck answer : IO Bool) then
            worst := some ((worst.getD .ruledOut).or now)
            answered := answered + 1
            if answered ≥ answersTried false then break
      else
        let answers ← candidates.filterM fun one => (differsCheck one : IO Bool)
        for answer in answers do
          if (← IO.monoMsNow) > stop then return .unknown
          let now ← saysFast compiled code run putAssumed restTemplate putRest answer
          if now == .caught then return .caught
          worst := some ((worst.getD .ruledOut).or now)
          answered := answered + 1
          if answered ≥ answersTried compiled then break
    -- It ran there, and no wrong answer could be made for it: that says nothing about the theorem.
    return worst.getD (if tried > 0 then .unknown else .unreached)
  return found.getD .unknown

/-- What one input of a run stands for: every value, or those that a constructor makes of others, or only what somebody chose. -/
inductive Pattern where
  | any
  | made (constructor : Name) (fields : List Pattern)
  | chosen
  deriving Inhabited

/-- The numbers that an input has to be able to be when a claim works it out: `n ||| 1` is no even one, `n % 1000` no larger one. -/
def wantedOf (type claim : Expr) : MetaM (List Int) := do
  let written := (← inClaim type claim).2
  let near := written.flatMap fun n => [n, n + 1]
  return (([0, 1] ++ near ++ points (hash (toString claim)).toNat (hasSign type))).eraseDups.filter fun n => hasSign type || n ≥ 0

/-- Whether some value of the one variable in `e` makes it `number`. It is looked for where the usual sums leave it. -/
unsafe def canBe (e variable_ : Expr) (number : Int) : MetaM Bool := do
  let type ← inferType e
  let there := ([-3, -2, -1, 0, 1, 2, 3].map (number + ·)) ++ [2 * number, number / 2, -number, number + 2 ^ 64, number % 2 ^ 64]
  there.anyM fun one => do
    if (← inferType variable_).isConstOf ``Nat && one < 0 then return false
    let some (value, _) ← observing? (value (← inferType variable_) [one]) | return false
    let some is ← observing? (do mkEq (← asInt (e.replaceFVar variable_ value) type) (toExpr number)) | return false
    return (← holds false is) == some true

/-- The pattern of an input `e` of a claim about `values`. A variable counts once in a run: `f n n` says nothing about `f 1 2`. -/
unsafe def patternOf (values : Array Expr) (claim : Expr) (used : IO.Ref (Array Expr)) (e : Expr) : MetaM Pattern := do
  let type ← inferType e
  if (← isProof e) || (← whnfR type).isSort || (← isClass? type).isSome then return .any
  if ← Breaks.isWidth values ((values.idxOf? e).getD values.size) then return .any
  let fresh := fun one => return !(← used.get).contains one
  if e.isFVar then
    let free ← fresh e
    used.modify (·.push e)
    return if free then .any else .chosen
  let inside := values.filter fun one => e.containsFVar one.fvarId!
  if isNumber type && !type.isConstOf ``Bool then
    if h : inside.size = 1 then
      if ← fresh inside[0] then
        if ← (← wantedOf type claim).allM (canBe e inside[0]) then
          used.modify (·.push inside[0])
          return .any
  if type.isConstOf ``Nat then
    match (← whnfR e).nat? <|> (← whnfR e).rawNatLit? <|> e.nat? with
    | some n => return if n ≤ 64 then n.repeat (fun of => .made ``Nat.succ [of]) (.made ``Nat.zero []) else .chosen
    | none =>
      if e.isAppOfArity ``HAdd.hAdd 6 then
        let some n := e.appArg!.nat? | return .chosen
        if n > 64 then return .chosen
        let from_ ← patternOf values claim used e.appFn!.appArg!
        return n.repeat (fun of => .made ``Nat.succ [of]) from_
  let made ← whnfR e
  let some (.ctorInfo info) := made.getAppFn.constName?.bind (← getEnv).find? | return .chosen
  if made.getAppNumArgs != info.numParams + info.numFields || isNumber type && ![``Bool, ``Nat].any type.isConstOf then return .chosen
  return .made info.name (← (made.getAppArgs.toList.drop info.numParams).mapM (patternOf values claim used))

/-- Whether the runs of a function, a row of inputs each, leave no value out. -/
partial def leavesNothing (env : Environment) (rows : List (List Pattern)) : Bool :=
  match rows with
  | [] => false
  | [] :: _ => true
  | _ =>
    let made := rows.firstM fun row => match row with | .made name _ :: _ => some name | _ => none
    let kinds := made.bind fun name => match env.find? name with
      | some (.ctorInfo info) => match env.find? info.induct with | some (.inductInfo type) => some type.ctors | _ => none
      | _ => none
    let whole := rows.filterMap fun row => match row with | .any :: rest => some rest | _ => none
    leavesNothing env whole || (kinds.any fun kinds => kinds.all fun kind =>
      let fields := match env.find? kind with | some (.ctorInfo info) => info.numFields | _ => 0
      leavesNothing env (rows.filterMap fun row => match row with
        | .any :: rest => some (List.replicate fields .any ++ rest)
        | .made name inside :: rest => if name == kind then some (inside ++ rest) else none
        | _ => none))

/-- Whether the claims run `code` on every input there is, each in one of its runs. -/
unsafe def runsAll (code : Name) (arity : Nat) (claims : List Expr) : MetaM Bool := do
  let rows ← claims.flatMapM fun claim => do
    let found ← opened claim fun values assumed rest => do
      let runs ← IO.mkRef []
      for part in rest :: assumed do
        Meta.forEachExpr' part fun one => do
          if one.isAppOfArity code arity && !one.hasAnyFVar (fun id => !values.any (·.fvarId! == id)) then runs.modify (one.getAppArgs :: ·)
          return true
      (← runs.get).eraseDups.mapM fun run => do
        let used ← IO.mkRef #[]
        run.toList.mapM (patternOf values rest used)
    return found.getD []
  return leavesNothing (← getEnv) rows

/-- The numbers that the code writes down, itself or in the shipped code that it runs. -/
partial def writtenIn (ships : Name → Bool) (code : Name) : MetaM (List Int) := do
  let found ← IO.mkRef #[]
  let mut seen : NameSet := {}
  let mut open_ := [code]
  repeat
    let name :: rest := open_ | break
    open_ := rest
    if seen.contains name || !ships name then continue
    seen := seen.insert name
    let some value := ((← getEnv).find? name).bind (·.value?) | continue
    open_ := value.getUsedConstants.toList ++ open_
    value.forEach fun part => do
      if let .lit (.natVal n) := part then found.modify (·.push (n : Int))
      else if let some (_, _, one) := part.app3? ``Neg.neg then
        if let some n := (one.app3? ``OfNat.ofNat).bind (·.2.1.rawNatLit?) then found.modify (·.push (-(n : Int)))
  return (← found.get).toList.eraseDups

/-- `one` with `number` in one of its places. -/
partial def withSlot (type one : Expr) (slot : Nat) (number : Int) : MetaM Expr := do
  let some (made, fields) ← Breaks.recordOf type | return (← value type [number]).1
  let mut left := slot
  let mut parts := fields.mapIdx fun i _ => Expr.proj type.constName! i one
  for (field, i) in fields.zipIdx do
    let size := (← slots field).length
    if left < size then parts := parts.set! i (← withSlot field parts[i]! left number); break
    left := left - size
  return mkAppN (mkConst made) parts

/-- [PROVER-HOLES] What the claims make of a function that answers at `point` what it answers for another input, `froms`: for each of
those the worst that is seen before one claim is false. A claim such as `3 ≤ f x ∧ f x ≤ 9` notices nonsense and takes every one of them. -/
unsafe def swapped (compiled : Bool) (code : Name) (mine : List Target) (point : Int) (froms : List Int) (stop : Nat) : MetaM (List (Int × Seen)) := do
  let state : IO.Ref (List (Int × Seen)) ← IO.mkRef (froms.map (·, .ruledOut))
  -- What tells the answers for two inputs apart is often a number between them, such as the count beside a capacity.
  let more := froms.flatMap fun from_ => [from_, (from_ + point) / 2]
  for target in mine do
    discard <| opened target.claim fun values assumed rest => do
      let mut tried := 0
      let mut idle : Std.HashMap Int Nat := {}
      for at_ in List.range tries do
        if (← state.get).all fun (from_, was) => was == .caught || was == .ruledOut && idle.getD from_ 0 ≥ 24 then break
        if tried ≥ (if compiled then 24 else 60) then break
        -- What was not asked in time is not known.
        if (← IO.monoMsNow) > stop then state.modify (·.map fun (one, was) => (one, was.or (if was == .caught then .caught else .unknown))); break
        if at_ % 4 == 3 then Meta.resetCache
        let numbers ← chosen target values point at_ more
        unless ← reaches target numbers point do continue
        let put := fun (e : Expr) => (e.replaceFVars values numbers).headBeta
        let speaksOf := fun (one : Expr) => (one.find? (·.isConstOf code)).isSome
        let putAssumed ← assumed.toArray.mapM fun one => do
          let there := put one
          return (!speaksOf there, there, ← if speaksOf there then pure none else holds compiled there)
        if putAssumed.any fun (known, _, said) => known && said == some false then continue
        let run := target.run.map (·.beta numbers)
        let head ← mkConstWithLevelParams code
        let env ← getEnv
        let same := fun (one other : Expr) => (Kernel.isDefEq env {} one other).toOption == some true
        let right := mkAppN head run
        let mut answers : List (Expr × Seen) := []
        let mut differs := false
        for (from_, before) in ← state.get do
          if before == .caught || before == .ruledOut && idle.getD from_ 0 ≥ 24 then continue
          let there ← withSlot target.type run[target.parameter]! target.slot from_
          let answer := mkAppN head (run.set! target.parameter there)
          let mut alike := same answer right
          if compiled && !alike then alike := (← observing? (do holds true (← mkEq answer right))).join == some true
          if alike then idle := idle.insert from_ (idle.getD from_ 0 + 1); continue
          differs := true
          let now ← match answers.find? fun (one, _) => same one answer with
            | some (_, now) => pure now
            | none =>
              -- What the kernel works out of a recursion cannot be compiled.
              let shown := if compiled then answer else (Kernel.whnf env {} answer).toOption.getD answer
              let now ← saysFast compiled code run putAssumed none (put rest) shown
              answers := (answer, now) :: answers
              pure now
          state.modify (·.map fun (one, was) => if one != from_ then (one, was) else (one, if now == .caught then now else was.or now))
        if differs then tried := tried + 1
  state.get

/-- `answer<TAB>why` for one theorem and one definition that it names. -/
unsafe def asked (expands ships : Name → Bool) (seed : UInt64) (swaps : IO.Ref (List (String × Seen))) (code : Name) (statement : Expr) : MetaM String := do
  let compiled := Breaks.overTrees (← getEnv) code
  Breaks.sampleSource code
  let spelled := fun claim => do Core.betaReduce (← deltaExpand claim expands)
  let arity ← arityOf code
  if arity == 0 then
    -- What can be told apart holds no function that somebody could run on chosen inputs.
    let plain ← observing? (do synthInstance (← mkAppM ``DecidableEq #[(← getConstInfo code).type]))
    return if plain.isSome then "holds\t" else "undecided\tit is a value with functions in it, and nobody asks what the theorem says of those"
  let spelt ← (← claims expands statement).mapM spelled
  let all ← spelt.flatMapM (targets ships code)
  if all.isEmpty then return "elsewhere\tit runs it on no input of its own"
  let stop := (← IO.monoMsNow) + longest
  let mut unknown := none
  for place in (all.map fun one => (one.parameter, one.slot)).eraseDups do
    let mine := all.filter fun one => (one.parameter, one.slot) == place
    let type := (mine.head!).type
    let numbers := if type.isConstOf ``Bool then [1, 0] else (points (hash (toString statement)).toNat (hasSign type)).take (if isNumber type then sizes.length else 2)
    for point in numbers do
      let mut worst := none
      for target in mine do
        if worst == some .caught then break
        let now ← withoutModifyingMCtx (seen compiled code target point stop)
        Meta.resetCache
        worst := some (if now == .caught then now else (worst.getD now).or now)
      let where_ := s!"input {place.1 + 1}{if place.2 == 0 then "" else s!", part {place.2 + 1},"} is {if isNumber type then toString point else s!"sample {point}"}"
      if worst == some .open then return s!"hole\tno wrong answer makes it false where {where_}"
      if worst == some .unreached then return s!"hole\tit never runs it where {where_}, or any number of that size"
      -- Larger numbers only make it harder to work out.
      if worst == some .unknown then unknown := some where_; break
  if unknown.isNone then swap compiled all
  let whole ← runsAll code arity spelt
  return match unknown with
    | some where_ => s!"undecided\tLean cannot work out in time what it says where {where_}"
    | none => if whole then "holds\t" else "elsewhere\tit runs it only on inputs that somebody chose"
where
  /-- Every theorem of the file is asked the same, so that one can answer for what another one lets through. -/
  swap (compiled : Bool) (all : List Target) : MetaM Unit := do
    let written := (← writtenIn ships code).flatMap fun n => [n, n + 1, n - 1]
    let stop := (← IO.monoMsNow) + longest
    for place in (all.map fun one => (one.parameter, one.slot)).eraseDups do
      let mine := all.filter fun one => (one.parameter, one.slot) == place
      let type := (← mine.head!.slotType)
      let there := points seed.toNat (hasSign type)
      let numbers := if type.isConstOf ``Bool then [1, 0] else there.take (if isNumber type then (if compiled then 3 else sizes.length) else 2)
      let froms := if !isNumber type || type.isConstOf ``Bool then (if compiled then [0, 1] else [0, 1, 2, 3]) else
        ((written ++ [0, 1] ++ there).eraseDups.filter fun n => hasSign type || n ≥ 0).take (if compiled then 4 else 8)
      for point in numbers do
        for (from_, now) in ← withoutModifyingMCtx (swapped compiled code mine point (froms.filter (· != point)) stop) do
          swaps.modify ((s!"input {place.1 + 1}{if place.2 == 0 then "" else s!", part {place.2 + 1},"} is {if isNumber type then toString point else s!"sample {point}"}, what it answers for {from_}", now) :: ·)
        Meta.resetCache

/-- Precomputed reachability table for definitions in proof modules so `expandable` is O(1). -/
partial def reachableOwn (env : Environment) (start : Name) : NameSet :=
  visit [start] {}
where
  visit : List Name → NameSet → NameSet
    | [], seen => seen
    | name :: rest, seen =>
      if seen.contains name || !Breaks.ownModule env name then visit rest seen
      else
        let uses := fun (info : ConstantInfo) => info.getUsedConstantsAsSet.toList ++ (if info matches .thmInfo _ then [] else info.all)
        let runs := (env.find? (Compiler.mkUnsafeRecName name)).elim [] uses
        visit ((env.find? name).elim rest fun info => uses info ++ runs ++ rest) (seen.insert name)

end Holes

unsafe def main (args : List String) : IO UInt32 := do
  let [module, answers] := args | IO.eprintln "usage: Holes.lean <proof module> <file of the auditor's answers>"; return 2
  let lines := (← IO.FS.lines answers).toList.map (·.splitOn "\t")
  let aboutList := lines.filterMap fun line => if line.head! == "about" then some (line[1]!, line.drop 2) else none
  let aboutMap : Std.HashMap String (List String) :=
    aboutList.foldl (init := {}) fun acc (k, v) => if acc.contains k then acc else acc.insert k v
  let shippedSet : NameSet :=
    (lines.filterMap fun line => if line.head! == "shipped" then some (line.drop 1) else none).flatten.foldl
      (init := {}) fun acc s => acc.insert s.toName
  initSearchPath (← findSysroot)
  enableInitializersExecution
  let env ← importModules #[{ module := `Sampling }, { module := module.toName }] {} (loadExts := true)
  -- About compiled code Crush.lean asks which inputs were picked.
  if env.contains `LlvmSubset.Module then return 0
  let limits := KVMap.setNat (KVMap.setNat {} `synthInstance.maxHeartbeats 0) `synthInstance.maxSize 100000
  let ctx : Core.Context := { fileName := "holes", fileMap := default, maxHeartbeats := 0, options := limits }
  let some index := env.getModuleIdx? module.toName | IO.eprintln s!"{module} is not loaded"; return 2
  let shown := fun (name : Name) => (privateToUserName name).toString (escape := false)
  let ships := fun name => (env.getModuleIdxFor? name).any fun idx => shippedSet.contains (Breaks.homeOf env idx)
  -- Collect all wanted code names from `about` and resolve them in a single pass over `moduleData`
  -- preserving exact first-match order.
  let wantedCodes : Std.HashSet String :=
    aboutList.foldl (init := {}) fun acc (_, codes) => codes.foldl (init := acc) fun s c => s.insert c
  let mut byShown : Std.HashMap String Name := {}
  for mdata in env.header.moduleData do
    if byShown.size == wantedCodes.size then break
    for cname in mdata.constNames do
      let s := shown cname
      if wantedCodes.contains s && !byShown.contains s then
        byShown := byShown.insert s cname
  -- Precompute `spelled` definitions and transitive constant reachability for proof-module definitions once.
  let mut spelledSet : NameSet := {}
  let mut theirsDefns : Array (Name × NameSet) := #[]
  for idx in [0:env.header.modules.size] do
    let modName := env.header.modules[idx]?.elim .anonymous (·.module)
    let isOwn := ![`Init, `Std, `Lean, `Sampling].any (·.isPrefixOf modName)
    if !isOwn then continue
    let isTheirs := !shippedSet.contains modName
    for cname in env.header.moduleData[idx]!.constNames do
      if let some info@(.defnInfo _) := env.find? cname then
        if info.type.getForallBody.isProp then
          spelledSet := spelledSet.insert cname
        if isTheirs then
          theirsDefns := theirsDefns.push (cname, Holes.reachableOwn env cname)
  -- Collect all `(theorem, code, expands)` jobs in exact deterministic order.
  let mut jobs : Array (Name × Name × Expr × (Name → Bool)) := #[]
  for name in env.header.moduleData[index.toNat]!.constNames do
    let some (.thmInfo info) := env.find? name | continue
    if isPrivateName name then continue
    let some codes := aboutMap[shown name]? | continue
    let named := codes.filterMap fun code => byShown[code]?
    let namedSet : NameSet := named.foldl (init := {}) fun s n => s.insert n
    let mut expSet : NameSet := spelledSet
    for (dname, reached) in theirsDefns do
      if !namedSet.contains dname && named.any reached.contains then
        expSet := expSet.insert dname
    let expands : Name → Bool := fun n => !namedSet.contains n && expSet.contains n
    let usedInType := info.type.getUsedConstants
    let usedExpanded := usedInType ++ (usedInType.filter expands).flatMap fun one =>
      ((env.find? one).bind (·.value?)).elim #[] (·.getUsedConstants)
    for code in named do
      unless !env.isProjectionFn code && (env.find? code).any (fun ci => ci matches .defnInfo _ | .opaqueInfo _) do continue
      unless usedExpanded.contains code do continue
      jobs := jobs.push (name, code, info.type, expands)
  -- Run jobs sequentially in-process: `Breaks.sampleSource`, `Breaks.sampleOwn`, and `evalExpr`
  -- call `addAndCompile` against Lean's process-global VM symbol table, which is not thread-safe.
  let out ← IO.getStdout
  let seed := jobs.foldl (init := (7 : UInt64)) fun seed (_, _, type, _) => mixHash seed (hash (toString type))
  let mut taken : Array (Name × Name × List (String × Holes.Seen)) := #[]
  for (name, code, thmType, expands) in jobs do
    let swaps ← IO.mkRef []
    let (said, _) ← (do try Holes.asked expands ships seed swaps code thmType catch _ => return "undecided\tLean cannot make inputs for it" : MetaM String).run'.toIO ctx { env }
    out.putStrLn s!"{said.splitOn "\t" |>.head!}\t{shown name}\t{shown code}\t{said.splitOn "\t" |>.getLast!}"
    out.flush
    taken := taken.push (name, code, ← swaps.get)
  for (name, code, swaps) in taken do
    let mut told : List (List String) := []
    for (what, seen) in swaps.reverse do
      if seen matches .caught | .ruledOut then continue
      let others := (taken.toList.filter fun (_, one, theirs) => one == code && theirs.contains (what, .caught)).map (shown ·.1)
      if told.contains others then continue
      told := others :: told
      out.putStrLn s!"loose\t{shown name}\t{shown code}\tit stays true with another answer: where {what}\t{" ".intercalate others}"
  out.flush
  IO.Process.exit 0
