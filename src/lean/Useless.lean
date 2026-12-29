import Sampling
import Std.Tactic.BVDecide
/-! [PROVER-JOINT] The useless copies of a shipped definition that `Breaks.lean` tries: one that always gives the same answer, hands
back what it was given, or never asks one of its conditions. -/

open Lean Meta

namespace Breaks

/-- The numbers that every useless function answers with. -/
def junk : List Int := [0, 1, -1, 2147483647]

/-- The numbers and texts that some code or a statement writes, worked out where it writes a sum of them. -/
structure Written where
  numbers : List Int := []
  texts : List String := []

/-- The number that a closed term stands for. -/
def worth (term : Expr) : MetaM (Option Int) := do
  let some type ← observing? (inferType term) | return none
  let whole ← match (← whnfR type).getAppFn.constName? with
    | some ``Int => pure (some term)
    | some ``Nat => some <$> mkAppM ``Int.ofNat #[term]
    | some ``Int64 => some <$> mkAppM ``Int64.toInt #[term]
    | some ``BitVec => some <$> mkAppM ``BitVec.toInt #[term]
    | some ``UInt64 => some <$> mkAppM ``Int.ofNat #[← mkAppM ``UInt64.toNat #[term]]
    | some ``UInt32 => some <$> mkAppM ``Int.ofNat #[← mkAppM ``UInt32.toNat #[term]]
    | _ => pure none
  let some whole := whole | return none
  let env ← getEnv
  let natural := fun (one : Expr) => match (Kernel.whnf env {} one).toOption with
    | some (.lit (.natVal number)) => some number
    | some (.const ``Nat.zero _) => some 0
    | _ => none
  match (Kernel.whnf env {} whole).toOption with
  | some (.app (.const ``Int.ofNat _) one) => return (natural one).map Int.ofNat
  | some (.app (.const ``Int.negSucc _) one) => return (natural one).map Int.negSucc
  | _ => return none

/-- What `term` writes, and what the definitions of `shipped` that it calls write. -/
partial def writes (shipped : List Name) (term : Expr) : StateRefT (NameSet × Written) MetaM Unit := do
  if let .lit (.strVal text) := term then return ← modify fun state => (state.1, { state.2 with texts := text :: state.2.texts })
  match term with
  | .mdata _ inner => writes shipped inner
  | .lam name type body info | .forallE name type body info =>
    if term.isForall && !body.hasLooseBVars then writes shipped type
    withLocalDecl name info type fun one => writes shipped (body.instantiate1 one)
  | .letE _ _ value body _ => writes shipped value; writes shipped (body.instantiate1 value)
  | .proj _ _ inner => writes shipped inner
  | _ =>
    if !term.hasFVar then
      if let some number ← worth term then modify fun state => (state.1, { state.2 with numbers := number :: state.2.numbers })
    let head := term.getAppFn
    if let .const name _ := head then
      if name == ``OfNat.ofNat then return
      let env ← getEnv
      let theirs := (env.getModuleIdxFor? name).any fun index => shipped.contains (homeOf env index)
      if (theirs || isMatcherCore env name) && !(← get).1.contains name then
        modify fun state => (state.1.insert name, state.2)
        if let some value := (env.find? name).bind (·.value?) then writes shipped value
    else if term.isApp then writes shipped head
    let kinds := (← getFunInfoNArgs head term.getAppNumArgs).paramInfo
    -- The width of a word and the type of a sum are no answers, and neither is the number of a register or a block.
    let numbered := head.constName?.any (`LlvmSubset).isPrefixOf
    for (one, at_) in term.getAppArgs.zipIdx do
      if kinds[at_]?.all (·.isExplicit) && !(numbered && (← inferType one).isConstOf ``Nat) then writes shipped one

/-- [PROVER-JOINT] What a useless copy of `code` may answer beside `junk`: every number and text in its body, in the shipped
definitions that it calls and in the statement. An error code is one of those, and `right, or refused` holds of code that always
refuses. -/
def writtenFor (shipped : List Name) (statement code : Expr) : MetaM Written := do
  let (_, _, found) ← (do writes shipped code; writes shipped statement).run ({}, {})
  return { numbers := (junk ++ found.numbers.reverse).eraseDups, texts := ("" :: found.texts.reverse).eraseDups }

/-- What `sampleNumbers` makes for the numbers of compiled code. -/
def numbersOfIr (known : Array Int) : Sampled Int :=
  ⟨fun n => if n % 4 == 0 then int (n / 4) else known[n / 4 % known.size]!, id⟩

/-- Makes every second number of a sample one that the statement or its functions have in them, and every fourth one beside such a
number: a rule that asks for the third way of owning and a full leaf at once is met by few other samples. The last sampler made is
the one that Lean takes. -/
def sampleNumbers (known : List Int) : MetaM Unit := do
  if known.isEmpty then return
  let near := known ++ known ++ known.map (· + 1) ++ known.map (· - 1)
  let list ← mkArrayLit (mkConst ``Int) (near.map toExpr)
  for value in [← mkAppM ``numbersOfIr #[list], ← mkAppOptM ``orKnown #[some (mkConst ``Int64), none, some list]] do
    let name ← mkFreshUserName `Breaks.numbersOfModule
    addAndCompile (.defnDecl { name, levelParams := [], type := ← inferType value, value, hints := .abbrev, safety := .safe })
    addInstance name .global 1000

/-- How a definition is told apart from every other one: two namespaces can each have an `ok`. -/
def fullName (name : Name) : String := name.toString (escape := false)

/-- Mix number `mix`: which stand-in each definition gets, or none where it stays as it ships. -/
def digits (sizes : List Nat) (mix : Nat) : List Nat := (sizes.foldl (fun (found, left) size => (left % size :: found, left / size)) ([], mix)).1.reverse

/-- How many mixes of the fields of a record are tried, and how many ways through the branches of a definition. -/
def pairs : Nat := 256

/-- What a useless function with this type can answer, as Lean terms: a constant of each kind. -/
partial def constants (known : Written) (type : Expr) : MetaM (List Expr) := do
  let type ← whnfR type
  if type.isConstOf ``Bool then return [mkConst ``Bool.false, mkConst ``Bool.true]
  if type.isConstOf ``String then return known.texts.map toExpr
  if type.isAppOfArity ``List 1 then return [← mkListLit type.appArg! []]
  if type.isAppOfArity ``Option 1 then
    return (← mkAppOptM ``Option.none #[some type.appArg!]) :: (← (← constants known type.appArg!).mapM fun one => mkAppM ``Option.some #[one])
  if type.isAppOfArity ``Prod 2 then
    return ← (← constants known type.appFn!.appArg!).flatMapM fun one => do (← constants known type.appArg!).mapM fun other => mkAppM ``Prod.mk #[one, other]
  if let .forallE name taken answer info := type then return (← constants known answer).map (Expr.lam name taken · info)
  if let some (made, fields) ← recordOf type then
    let all ← fields.mapM (constants known)
    let most := all.foldl (fun most one => max most one.length) 0
    if all.any (·.isEmpty) then return []
    -- `{ code := -2, value := 0 }` may be what a refusal looks like, so the fields get every mix when those are few.
    let count := all.foldl (· * ·.length) 1
    let row := fun (at_ : Nat) => if count ≤ pairs then digits (all.toList.map (·.length)) at_ else all.toList.map (at_ % ·.length)
    return (List.range (if count ≤ pairs then count else most)).map fun at_ => mkAppN (mkConst made) (all.zipWith (fun one i => one[i]!) (row at_).toArray)
  if let some (.inductInfo info) := type.constName?.bind (← getEnv).find? then
    if ownModule (← getEnv) info.name then return ← info.ctors.filterMapM fun made => return if (← getConstInfo made).type.isForall then none else some (mkConst made)
  known.numbers.filterMapM fun number => observing? (mkAppOptM ``Sampled.near #[some type, none, some (toExpr number)])

/-- What each side of `term` answers when it is an `if` or a `match`, whatever its condition says. What a side of a `match` binds is
nothing then, and the proof that a side gets is taken on trust: no answer depends on it. -/
def sides (term : Expr) : MetaM (Option (List Expr)) := do
  let args := term.getAppArgs
  let taken := fun (size : Nat) (all : List Expr) => some (all.map fun one => (mkAppN one (args.extract size args.size)).headBeta)
  if (term.isAppOf ``ite || term.isAppOf ``dite) && args.size ≥ 5 then
    let held := fun (claim : Expr) => mkApp (mkConst ``lcProof) claim
    return taken 5 (if term.isAppOf ``ite then [args[3]!, args[4]!]
      else [(mkApp args[3]! (held args[1]!)).headBeta, (mkApp args[4]! (held (mkApp (mkConst ``Not) args[1]!))).headBeta])
  if term.isAppOf ``cond && args.size ≥ 4 then return taken 4 [args[2]!, args[3]!]
  let some info ← term.getAppFn.constName?.bindM getMatcherInfo? | return none
  if args.size < info.arity then return none
  let first := info.numParams + 1 + info.numDiscrs
  return taken info.arity (← ((args.extract first info.arity).toList.zip info.altNumParams.toList).mapM fun (side, binds) => do
    let mut side := side
    -- A side that binds nothing takes a `Unit`. What it takes after that is given to the whole `match`, not bound by it.
    for _ in [0:max binds 1] do
      if side.isLambda && (binds > 0 || side.bindingDomain!.isConstOf ``Unit) then side := side.bindingBody!.instantiate1 (← nothing side.bindingDomain!)
    return side)
where
  nothing (type : Expr) : MetaM Expr := do
    if type.isConstOf ``Unit then return mkConst ``Unit.unit
    if type.isAppOf ``Eq then return mkApp (mkConst ``lcProof) type
    sampleOwn type
    mkAppOptM ``Sampled.near #[some type, none, some (toExpr (0 : Int))]

/-- `term` with one of its branches taking one side whatever its condition says, in each way there is. A branch that stands in it more
than once does so everywhere, since Lean writes a condition twice: as what it says and as how to decide it. -/
def oneWay (term : Expr) : MetaM (List Expr) := do
  let found ← IO.mkRef #[]
  term.forEach fun part => do
    if part.isApp then if let some ways ← sides part then found.modify (·.push (part, ways))
  let all := (← found.get).toList.flatMap fun (part, ways) => ways.map fun way => term.replace fun one => if one == part then some way else none
  if all.length > pairs then throwError "too many branches in the code" else return all

/-- What `term` can end with: each side of its last `if` or `match`, and of the ones in that. -/
partial def ends (term : Expr) : MetaM (List Expr) := do
  if let .lam name type body info := term then
    return ← withLocalDecl name info type fun one => do (← ends (body.instantiate1 one)).mapM (mkLambdaFVars #[one])
  if let .letE name type val body nondep := term then
    return ← withLetDecl name type val (nondep := nondep) fun one => do
      return (← ends (body.instantiate1 one)).map fun res =>
        if res.containsFVar one.fvarId! then .letE name type val (res.abstract #[one]) nondep else res
  let some ways ← sides term | return [term]
  return (← ways.mapM ends).flatten

/-- `term` with one of its ends answering a constant, in each way there is: the code is right on every way through but one. -/
partial def oneEnd (term : Expr) (top : Bool := true) : MetaM (List Expr) := do
  if let .lam name type body info := term then
    return ← withLocalDecl name info type fun one => do (← oneEnd (body.instantiate1 one) top).mapM (mkLambdaFVars #[one])
  if let .letE name type val body nondep := term then
    return ← withLetDecl name type val (nondep := nondep) fun one => do
      return (← oneEnd (body.instantiate1 one) top).map fun res =>
        if res.containsFVar one.fvarId! then .letE name type val (res.abstract #[one]) nondep else res
  if (← sides term).isNone then
    if top then return []
    let env ← getEnv
    return ((← constants { numbers := junk.take 3 } (← inferType term)).filter fun one =>
      term.hasFVar || (Kernel.isDefEq env {} term one).toOption != some true).take 4
  let args := term.getAppArgs
  let places ← if term.isAppOf ``ite || term.isAppOf ``dite then pure [3, 4] else if term.isAppOf ``cond then pure [2, 3] else do
    let some info ← term.getAppFn.constName?.bindM getMatcherInfo? | return []
    pure ((List.range info.numAlts).map (info.numParams + 1 + info.numDiscrs + ·))
  places.flatMapM fun at_ => return (← oneEnd args[at_]! false).map fun one => mkAppN term.getAppFn (args.set! at_ one)

/-- [PROVER-JOINT] The copies of `code` that take one side of an `if` or a `match` whatever its condition says, and those that
always end in the same place, such as the one that always refuses, or answer a constant at one of their ends. The shipped definitions that it calls are part of it. -/
def oneSided (shipped : List Name) (code : Expr) : MetaM (List (String × Expr)) := do
  let env ← getEnv
  let mut body := (← getConstInfo code.constName!).value!
  for _ in [0:8] do
    let calls := fun name => (env.getModuleIdxFor? name).any (fun at_ => shipped.contains (homeOf env at_)) && !isMatcherCore env name &&
      (env.find? name).any fun info => info matches .defnInfo _ && !(info.value!.getUsedConstants.any fun one => one == ``WellFounded.fix || one.getString! == "brecOn")
    body ← Core.betaReduce (← deltaExpand body calls)
  -- A condition that asks nothing about the input, such as `4294967296 = 0`, has one side only.
  body ← transform (← zetaReduce body) (post := fun part => do
    let args := part.getAppArgs
    if !(part.isAppOf ``ite || part.isAppOf ``dite) || args.size < 5 || args[1]!.hasFVar then return .done part
    let .ok held := Kernel.whnf env {} args[2]! | return .done part
    let side := if held.isAppOf ``Decidable.isTrue then args[3]! else if held.isAppOf ``Decidable.isFalse then args[4]! else part
    if side == part then return .done part
    return .done (mkAppN (if part.isAppOf ``dite then mkApp side held.appArg! else side) (args.extract 5 args.size)).headBeta)
  let single ← oneWay body
  if single.isEmpty then return []
  -- In a function that calls itself a side can use its own answer for a part of the input. Taken for another input it is no code. Code
  -- over trees has to be compiled, and Lean compiles no recursion that is written out.
  let trees := overTrees env code.constName!
  let all ← (single ++ (← ends body) ++ (← oneEnd body)).filterM fun one =>
    if trees && one.getUsedConstants.any (["rec", "brecOn"].contains ·.getString!) then pure false else isTypeCorrect one
  return all.zipIdx.map fun (one, i) => (s!"one side of its branches, {i + 1}", one)

/-- How many inputs of its own a definition is asked about, for answers that a useless copy may always give. -/
def asks : Nat := 24

/-- What `code` answers to input number `seed`, and whether it is worked out: a number or a choice, so that two answers that are the same
look the same. -/
def answerTo (code : Expr) (seed : Nat) : MetaM (Expr × Bool) := do
  forallTelescope (← inferType code) fun parameters _ => do
    let mut given := #[]
    for one in parameters do
      let some (value, _) ← valueFor #[] ((← inferType one).replaceFVars (parameters.extract 0 given.size) given) (mkNatLit seed) given.size
        | throwError "Lean has no input for {code}"
      given := given.push value
    let said := (mkAppN code given).headBeta
    if let some number ← worth said then
      return (← mkAppOptM ``Sampled.near #[some (← inferType said), none, some (toExpr number)], true)
    return match Kernel.whnf (← getEnv) {} said with
      | .ok (.const name levels) => (.const name levels, true)
      | _ => (said, false)

/-- What `code` answers to each of those inputs, always. An error code that it works out is one of these. -/
def ownAnswers (code : Expr) : MetaM (List (String × Expr)) := do
  let type ← inferType code
  sampleOwn type
  (List.range asks).mapM fun seed => do
    let (said, _) ← answerTo code seed
    return (s!"its answer to sample {seed}", ← forallTelescope type fun parameters _ => mkLambdaFVars parameters said)

/-- Whether one of those inputs shows that `one` and `code` answer differently. -/
def differs (one code : Expr) : MetaM Bool := do
  sampleOwn (← inferType code)
  (List.range asks).anyM fun seed => do
    let (ours, known) ← answerTo code seed
    let (theirs, clear) ← answerTo one seed
    return known && clear && ours != theirs

/-- The useless stand-ins for one definition. -/
structure Ways where
  /-- Each with its name. -/
  all : List (String × Expr)
  /-- How many of them, from the first, are constants and inputs. The others are taken from the code itself. -/
  plain : Nat
  /-- Which of them is its answer to each sample. -/
  answers : List Nat := []

/-- Every useless stand-in for the definition `code`, with its name: it answers a constant, hands back what it was given, takes one side
of its branches, or always gives an answer that the code gives once. One that is what ships is none. A name for a value can only be
nothing: a theorem that holds for more than one limit is no worse for it. -/
def standIns (shipped : List Name) (known : Written) (code : Expr) : MetaM Ways := do
  let env ← getEnv
  let same := fun (one other : Expr) => (Kernel.isDefEq env {} one other).toOption == some true
  -- What the code itself says is compared as it is written: nobody knows how long Lean takes to work out a division of any two words.
  let kept := fun (all : List (String × Expr)) (one : String × Expr) => if all.any (·.2 == one.2) then all else all ++ [one]
  let plain ← forallTelescope (← inferType code) fun parameters answer => do
    let given ← parameters.toList.filterM fun one => do isDefEq (← inferType one) answer
    -- Two numbers can be one word.
    let fixed := (← constants known answer).foldl (init := []) fun kept one => if kept.any (same · one) then kept else kept ++ [one]
    let all ← ((if parameters.isEmpty then fixed.take 1 else fixed) ++ given).mapM fun one => return (" ".intercalate ((((toString (← ppExpr one)).replace "Breaks.Sampled.near " "").splitOn "\n").map (·.trim)), ← mkLambdaFVars parameters one)
    -- Lean's kernel can take for ever to compare a constant with a product of two words, and an input tells them apart at once.
    all.filterM fun (_, one) => return (← differs one code <|> pure false) || !same one code
  if !(← inferType code).isForall then return { all := plain, plain := plain.length }
  let sided := (← oneSided shipped code).foldl kept plain
  let answers ← ownAnswers code
  let all := answers.foldl kept sided
  return { all, plain := plain.length, answers := answers.map fun (_, one) => all.findIdx (·.2 == one) }

/-- How long the solver of `bv_decide` may take for one question, in seconds. -/
def solverSeconds : Nat := 60

/-- Whether Lean can show that `copy` answers what `code` answers, whatever it is given. Such a copy is no broken one: code may ask
something that changes nothing, as whether a divisor is -1 before it takes a remainder in words that wrap. `hints` are theorems of the
proof file that may help: that a multiplication can be turned round is one that no tactic finds. -/
def showsTheSame (shipped : List Name) (code copy : Expr) (hints : List Name) : MetaM Bool := do
  let env ← getEnv
  let ours := fun name => (env.getModuleIdxFor? name).any (fun at_ => shipped.contains (homeOf env at_)) && (env.find? name).any (· matches .defnInfo _)
  let listed := fun (names : List Name) (mark : String) => mark.intercalate (names.map fun name => s!"_root_.{name}")
  let opened := s!"(repeat' (apply funext; intro)) <;> (try unfold {listed ((code.constName! :: copy.getUsedConstants.toList).eraseDups.filter ours) " "})"
  let solver := s!"bv_decide (timeout := {solverSeconds})"
  let given := if hints.isEmpty then [] else [s!"{opened} <;> grind only [{listed hints ", "}]", s!"{opened} <;> simp only [{listed hints ", "}]"]
  let ways := [s!"{opened} <;> (repeat' split) <;> first | with_reducible rfl | (simp_all only [beq_iff_eq]; done) | (simp_all only [beq_iff_eq]; omega)",
    s!"{opened} <;> {solver}", s!"{opened} <;> (repeat' split) <;> (simp_all only [beq_iff_eq]; {solver})", s!"{opened} <;> simp", s!"{opened} <;> (repeat' split) <;> (try subst_vars) <;> first | rfl | decide | (simp_all; done) | omega", s!"{opened} <;> grind"] ++ given
  let claim ← mkEq copy code
  let solverAt := (← findSysroot) / "bin" / "cadical"
  ways.anyM fun steps => withoutModifyingEnv <| withOptions (·.setString `sat.solver solverAt.toString) <| withCurrHeartbeats <|
      withTheReader Core.Context (fun at_ => { at_ with maxHeartbeats := 200000 * 1000, maxRecDepth := 2048 }) do
    let .ok tactic := Parser.runParserCategory env `tactic steps | return false
    -- Running out of depth over the equations of a recursion shows nothing either way.
    tryCatchRuntimeEx (handler := fun _ => return false) do
      let goal ← mkFreshExprMVar claim
      let (open_, _) ← Elab.runTactic goal.mvarId! tactic
      let proof ← instantiateMVars goal
      if !open_.isEmpty || proof.hasSorry || proof.hasExprMVar then return false
      -- The kernel has the last word.
      addDecl (.thmDecl { name := ← mkFreshUserName `Breaks.theSame, levelParams := [], type := claim, value := proof })
      return true

/-- What `showsTheSame` said, by the claim and the hints: theorems of one file ask about the same copies, and a hard one takes the solver
its whole time. -/
initialize saidTheSame : IO.Ref (Std.HashMap (Expr × Expr × List Name) Bool) ← IO.mkRef {}

/-- Whether the copy is shown to answer what the code does. Only a claim about what the files themselves define is remembered: a name that
was made up on the way can stand for something else the next time. -/
def answersTheSame (shipped : List Name) (code copy : Expr) (hints : List Name := []) : MetaM Bool := do
  let env ← getEnv
  unless (code.getUsedConstants ++ copy.getUsedConstants).all (env.getModuleIdxFor? · |>.isSome) do
    return ← showsTheSame shipped code copy hints
  if let some said := (← saidTheSame.get)[(code, copy, hints)]? then return said
  let said ← showsTheSame shipped code copy hints
  saidTheSame.modify (·.insert (code, copy, hints) said)
  return said

/-- Whether a changed recursion went as deep as it may since this was last set to `false`. -/
initialize wentDeepest : IO.Ref Bool ← IO.mkRef false

/-- Whether a copy may call itself no deeper. It leaves a mark, so that a recursion that a change made endless shows. -/
@[noinline] unsafe def deepest (left : Nat) : Bool := match left with
  | 0 => unsafeBaseIO (do wentDeepest.set true; return left == 0)
  | _ => false

/-- The body that Lean compiles for `name`: of a recursion, the one that calls itself. Nothing for what never runs: a proof, a type,
a match, and whatever is Lean's own. -/
def body (env : Environment) (name : Name) : MetaM (Option DefinitionVal) := do
  if !ownModule env name || isMatcherCore env name then return none
  let some info := env.find? (Compiler.mkUnsafeRecName name) <|> env.find? name | return none
  let .defnInfo info := info | return none
  let types ← forallTelescopeReducing info.type fun _ answer => return answer.isSort
  return if types then none else some info

/-! Lean's compiled code hands a division of signed words to the processor, which kills the program when the smallest word is divided
by -1. What ships may check for that, and a changed copy of it not. So every copy divides with these, which answer the same and leave
that one case out of the processor's hands. -/

def divInt64 (a b : Int64) : Int64 := if b == -1 then -a else a / b
def modInt64 (a b : Int64) : Int64 := if b == -1 then 0 else a % b
theorem divInt64_same (a b : Int64) : divInt64 a b = a / b := by
  unfold divInt64; split
  · next h => simp only [beq_iff_eq] at h; subst h; apply Int64.toInt_inj.1; simp [Int64.toInt_div, Int64.toInt_neg, Int.tdiv_neg]
  · rfl
theorem modInt64_same (a b : Int64) : modInt64 a b = a % b := by
  unfold modInt64; split
  · next h => simp only [beq_iff_eq] at h; subst h; apply Int64.toInt_inj.1; simp [Int64.toInt_mod, Int.tmod_neg]
  · rfl

def divInt32 (a b : Int32) : Int32 := if b == -1 then -a else a / b
def modInt32 (a b : Int32) : Int32 := if b == -1 then 0 else a % b
theorem divInt32_same (a b : Int32) : divInt32 a b = a / b := by
  unfold divInt32; split
  · next h => simp only [beq_iff_eq] at h; subst h; apply Int32.toInt_inj.1; simp [Int32.toInt_div, Int32.toInt_neg, Int.tdiv_neg]
  · rfl
theorem modInt32_same (a b : Int32) : modInt32 a b = a % b := by
  unfold modInt32; split
  · next h => simp only [beq_iff_eq] at h; subst h; apply Int32.toInt_inj.1; simp [Int32.toInt_mod, Int.tmod_neg]
  · rfl

def divInt16 (a b : Int16) : Int16 := if b == -1 then -a else a / b
def modInt16 (a b : Int16) : Int16 := if b == -1 then 0 else a % b
theorem divInt16_same (a b : Int16) : divInt16 a b = a / b := by
  unfold divInt16; split
  · next h => simp only [beq_iff_eq] at h; subst h; apply Int16.toInt_inj.1; simp [Int16.toInt_div, Int16.toInt_neg, Int.tdiv_neg]
  · rfl
theorem modInt16_same (a b : Int16) : modInt16 a b = a % b := by
  unfold modInt16; split
  · next h => simp only [beq_iff_eq] at h; subst h; apply Int16.toInt_inj.1; simp [Int16.toInt_mod, Int.tmod_neg]
  · rfl

def divInt8 (a b : Int8) : Int8 := if b == -1 then -a else a / b
def modInt8 (a b : Int8) : Int8 := if b == -1 then 0 else a % b
theorem divInt8_same (a b : Int8) : divInt8 a b = a / b := by
  unfold divInt8; split
  · next h => simp only [beq_iff_eq] at h; subst h; apply Int8.toInt_inj.1; simp [Int8.toInt_div, Int8.toInt_neg, Int.tdiv_neg]
  · rfl
theorem modInt8_same (a b : Int8) : modInt8 a b = a % b := by
  unfold modInt8; split
  · next h => simp only [beq_iff_eq] at h; subst h; apply Int8.toInt_inj.1; simp [Int8.toInt_mod, Int.tmod_neg]
  · rfl

def guards : List (Name × Expr) :=
  [(`Int64, ``divInt64, ``modInt64), (`Int32, ``divInt32, ``modInt32), (`Int16, ``divInt16, ``modInt16), (`Int8, ``divInt8, ``modInt8)].flatMap fun (word, div, mod) =>
    let last := word.getString!
    [(word ++ `div, mkConst div), (word ++ `mod, mkConst mod),
     (Name.mkSimple s!"instDiv{last}", mkApp2 (mkConst ``Div.mk [0]) (mkConst word) (mkConst div)),
     (Name.mkSimple s!"instMod{last}", mkApp2 (mkConst ``Mod.mk [0]) (mkConst word) (mkConst mod))]

/-- `e` with every division that can kill the program replaced by the one that cannot. -/
def guarded (e : Expr) : Expr := e.replace fun
  | .const name _ => (guards.find? (·.1 == name)).map (·.2)
  | _ => none

/-- Compiles again, beside each other, every definition that `tests` run. The proof files were compiled for the shipped code. Lean
settles for each function which of its arguments the caller has to free, a broken copy may settle it differently, and a caller
that does not know frees memory twice. -/
partial def compiledAgain (tests : List Expr) : MetaM (List Expr) := do
  let env ← getEnv
  let named := fun (name : Name) => (Compiler.isUnsafeRecName? name).getD name
  let uses := fun (e : Expr) => (e.getUsedConstants.map named).toList
  let rec visit (names : List Name) (found : NameMap DefinitionVal) : MetaM (NameMap DefinitionVal) := do
    let name :: rest := names | return found
    if found.contains name then return ← visit rest found
    let some info ← body env name | visit rest found
    visit (uses info.value ++ rest) (found.insert name info)
  let found ← visit (tests.flatMap uses) {}
  let again := fun (name : Name) => `again ++ name
  let renamed := fun (e : Expr) => e.replace fun
    | .const name levels => if found.contains (named name) then some (.const (again (named name)) levels) else none
    | _ => none
  let all := found.toList.map fun (name, _) => again name
  let copies := found.toList.map fun (name, info) =>
    { info with name := again name, value := guarded (renamed info.value), safety := .unsafe, hints := .opaque, all }
  -- What a proof says of the shipped code need not hold of a broken copy, and no proof runs.
  withOptions (debug.skipKernelTC.set · true) do addAndCompile (.mutualDefnDecl copies)
  return tests.map fun test => guarded (renamed test)

/-- Runs `work` with the test that Lean compiled, inside the one interpreter that it is called from. Called from outside, each call gets
an interpreter of its own, which works out every constant of the emitted module again. `kind` is the type `τ` of the test. Without a compiled test, unless there `must` be one,
the kernel is asked. -/
unsafe def within {τ α : Type} (kind : Expr) (tests : List Expr) (must : Bool) (work : Option τ → MetaM α) : MetaM α := do
  let test :: _ := tests | work none
  let call ← withLocalDeclD `work (← mkArrow kind (mkConst ``Nat)) fun work => mkLambdaFVars #[work] (.app work test)
  let calls ← try evalExpr (List ((τ → Nat) → Nat)) (← mkAppM ``List #[← inferType call]) (← mkListLit (← inferType call) [call]) (safety := .unsafe)
    catch e => if must then throw e else return ← work none
  let (core, coreState, context, state) := (← readThe Core.Context, ← getThe Core.State, ← readThe Meta.Context, ← getThe Meta.State)
  let answer ← IO.mkRef none
  let inside := fun test => unsafeBaseIO do
    answer.set (some (← (((work (some test)).run context state).run core coreState).toBaseIO))
    return 1
  if (calls.map (· inside)).sum == 0 then throwError "the statement did not run"
  match ← answer.get with
  | some (.ok ((said, state), coreState)) => set coreState; set state; return said
  | some (.error e) => throw e
  | none => throwError "the statement did not run"

/-- What `work` says beside the proofs `module`, as Lean finds them and the code on its search path now. -/
unsafe def beside (module : Name) (work : MetaM (List String)) : IO (List String × Environment) := do
  let env ← importModules #[{ module := `Useless }, { module }] {} (loadExts := true)
  let limits := KVMap.setNat (KVMap.setNat (KVMap.setNat {} `synthInstance.maxHeartbeats 0) `synthInstance.maxSize 100000) `maxRecDepth 100000
  let ctx : Core.Context := { fileName := "breaks", fileMap := default, maxHeartbeats := 0, maxRecDepth := 100000, options := limits }
  return ((← work.run'.toIO ctx { env }).1, env)

/-- The types of the inputs of function number `at_`, when the module says them in one of its names, as in `less(i64,i64)`. -/
def signature (env : Environment) (module : Name) (at_ : Nat) : Option (List String) :=
  (((env.getModuleIdxFor? (module ++ `module)).map fun index => env.header.moduleData[index.toNat]!.constNames).getD #[]).toList.firstM fun name => do
    let .defnInfo info ← env.find? name | none
    guard (name.getPrefix == module && info.type.isConstOf ``Nat && (info.value.rawNatLit? == some at_ || info.value.nat? == some at_))
    let [_, inputs] := (name.getString!.splitOn "(") | none
    return ((inputs.dropRight 1).splitOn ",").filter (· != "")

/-- The functions of its module that `value`, a function of emitted IR, calls by their numbers. -/
partial def called (value : Expr) : List Nat :=
  if value.isAppOfArity `LlvmSubset.Callee.fn 1 then
    (value.appArg!.rawNatLit? <|> value.appArg!.nat?).toList
  else value.getAppArgs.toList.flatMap called

/-- The function of a module of emitted IR that a name of it stands for: `fn3` for `name := 3`. -/
def functionOf (env : Environment) (name : Name) : Option Name :=
  match env.find? name, Kernel.whnf env {} (mkConst name) with
  | some (.defnInfo _), .ok (.lit (.natVal at_)) => some (name.getPrefix ++ Name.mkSimple s!"fn{at_}") |>.filter env.contains
  | _, _ => none

/-- How many milliseconds the mixes of one theorem get. Past it the theorem is undecided. -/
def limit : Nat := 60000

/-- How many pages of memory the check may hold before it gives up: eight gigabytes, of which the proofs and Lean take one or two. -/
def pages : Nat := 2000000

/-- Lean's kernel can take for ever over one 64-bit number, and nothing inside this program can stop it. So a theorem that takes
twice its time, or all the memory, ends the program, and whoever started it goes on with the theorems that are left. `since` holds
when the check of the present one began. Only Linux says how much memory a program holds. -/
partial def watch (since : IO.Ref Nat) : IO Unit := do
  IO.sleep 250
  let held := (← (IO.FS.readFile "/proc/self/statm").toBaseIO).toOption.bind fun line => (line.splitOn " ")[1]?.bind (·.toNat?)
  if (← IO.monoMsNow) > (← since.get) + 2 * limit then IO.eprintln "the time was up"; IO.Process.exit 3
  if held.any (· > pages) then IO.eprintln "it took too much memory"; IO.Process.exit 3
  watch since

/-- The definitions that `names` holds between semicolons. -/
def definitions (names : String) : List Name := (names.splitOn ";").map (·.toName)

/-- The inputs of a signer in their own order first, then every way of handing them out. -/
def tried (first : Option Expr) (others : Option (Expr × Bool)) : MetaM (Option (Expr × Bool)) := do
  let some first := first | return others
  let some (others, whole) := others | return some (.lam `seed (mkConst ``Nat) first .default, false)
  withLocalDeclD `seed (mkConst ``Nat) fun seed => do
    let later := (mkApp others (← mkAppM ``Nat.pred #[seed])).headBeta
    return some (← mkLambdaFVars #[seed] (← mkAppM ``cond #[← mkAppM ``Nat.beq #[seed, mkNatLit 0], first, later]), whole)

/-- Lets Lean compare two values of the type `name`, and first those of the types in it, where their author left that out: what a
run leaves in memory is part of what a theorem says of it. Lean derives and checks this. A type it can't do that for stays as it is. -/
partial def compares (name : Name) : MetaM Unit := do
  let env ← getEnv
  unless ownModule env name do return
  let some (.inductInfo info) := env.find? name
    -- An abbreviation, such as `Log` for a list of actions.
    | ((env.find? name).bind (·.value?)).forM fun value => value.getUsedConstants.forM compares
  if !info.levelParams.isEmpty || info.numParams + info.numIndices != 0 then return
  if (← observing? do synthInstance (← mkAppM ``DecidableEq #[mkConst name])).isSome then return
  for one in info.ctors do
    for field in (← getConstInfo one).type.getUsedConstants do unless field == name do compares field
  resetSynthInstanceCache -- it remembers that there was none
  discard <| observing? do
    liftCommandElabM (throwOnError := true) <| Elab.Command.elabCommand <| ← `(command| deriving instance DecidableEq for $(mkIdent name))

set_option hygiene false in -- the names are those of `LlvmSubset`, which this file does not import
/-- `for some number v, the compiled code answers v and P v` speaks of its answer only, so running it decides it. Lean checks
this instance as any other. It is made here because a proof about generated code comes without `LlvmSubset`. -/
def sampleRuns : MetaM Unit := do
  let env ← getEnv
  if !env.contains `LlvmSubset.Val || env.contains `ranDecides then return
  liftCommandElabM <| Elab.Command.elabCommand <| ← `(command|
    instance ranDecides (ran : Except ε LlvmSubset.Val) (P : Int → Prop) [DecidablePred P] : Decidable (∃ v, ran = .ok (.int v) ∧ P v) :=
      match ran with
      | .ok (.int v) => decidable_of_iff (P v) ⟨fun h => ⟨v, rfl, h⟩, fun ⟨_, same, h⟩ => by cases same; exact h⟩
      | .ok (.ptr ..) | .ok (.pair ..) | .ok .poison | .error _ => .isFalse fun ⟨_, same, _⟩ => by cases same)
  compares `LlvmSubset.St
  -- A run that is undefined promises nothing, so any answer is as good as the shipped one there.
  liftCommandElabM <| Elab.Command.elabCommand <| ← `(command|
    def answersAlike (shipped changed : Except ε (LlvmSubset.Val × LlvmSubset.St)) : Bool :=
      match shipped, changed with
      | .ok (.poison, _), _ | .error _, _ => true
      | .ok (one, _), .ok (other, _) => decide (one = other)
      | .ok _, .error _ => false)
  -- Function `one` when change `asked` moves one of its inputs: where input `place` is `point`, it goes on with `from_`, or crashes.
  liftCommandElabM <| Elab.Command.elabCommand <| ← `(command|
    def movedInput (asked : Nat) (moves : List (Nat × Nat × Nat × Int × Option Int)) (one : LlvmSubset.Func) : LlvmSubset.Func :=
      match moves.lookup asked, one.blocks with
      | some (place, bits, point, from_), entry :: rest =>
        let input := entry.params.getD place 0
        let other : List LlvmSubset.Instr := match from_ with | some from_ => [.const 1000003 from_] | none => []
        ⟨{ entry with
            params := entry.params.set place 1000001
            body := [.const 1000002 point, .icmp 1000004 .eq (.int bits) 1000001 1000002] ++ other ++ [.select input 1000004 1000003 1000001] ++ entry.body } :: rest⟩
      | _, _ => one)

unsafe def run (given : Array Int) (module : Name) (codes : List Name) (sound : List String) : MetaM (List String) := do
  let env ← getEnv
  let some index := env.getModuleIdx? module | throwError "{module} is not loaded"
  for code in codes do unless env.contains code do throwError "{code} is not defined"
  let some code := codes.head? | throwError "no definition is named"
  sampleSource code
  sampleRuns
  let shown := fun (name : Name) => (privateToUserName name).toString (escape := false)
  let mut asked := []
  for name in env.header.moduleData[index.toNat]!.constNames do
    let some (.thmInfo info) := env.find? name | continue
    if sound.contains (shown name) && codes.any (speaksOf env · info.type) then
      let test ← if given.isEmpty then computed given info.type else tried (← inOrder given info.type) (← computed given info.type)
      asked := { name, test := test.map (·.1), whole := test.any (·.2) : Asked } :: asked
  let now ← getEnv
  let ask ← if overTrees env code then do
      let tests := asked.filterMap (·.test)
      -- A function on its own comes out of `evalExpr` in a form that cannot be called; one inside a list does not.
      let kind ← mkArrow (mkConst ``Nat) (mkConst ``Bool)
      let runs ← evalExpr (List (Nat → Bool)) (← mkAppM ``List #[kind]) (← mkListLit kind (← compiledAgain tests)) (safety := .unsafe)
      let named := tests.zip runs
      pure fun test => (named.find? (·.1 == test)).elim (fun _ => pure (pure none)) fun (_, run) => endsWith run
    else pure fun test seed => pure (pure (holdsAt now test seed))
  let more := if env.contains `LlvmSubset.Module then more else samples
  (← answers ask asked (if given.isEmpty then samples else ways) (more := more)).mapM fun (name, answer) => do
    let statement ← ppExpr ((env.find? name).get!.type)
    let line := " ".intercalate ((statement.pretty (width := 100000)).splitOn "\n" |>.map (·.trim))
    return s!"{answer}\t{shown name}\t{line}"

end Breaks
