import Copies
/-! [PROVER-JOINT] Whether the theorems of a proof file still hold once the code they are about is broken.

The proof file is loaded beside a broken copy of the shipped module, so each of its statements is now about the broken
code. A statement counts as contradicted only when it computes to false for some input: then what it says depends on what
the code answers. That its proof no longer fits shows nothing, because a proof may be tied to the text of the code while
its statement is true of any code. A statement that Lean cannot compute never counts.

  lean -o <proofs>/Sampling.olean Sampling.lean
  LEAN_PATH=<broken>:<proofs> lean --run Breaks.lean <proof module> <definition> <theorem>...
with the definitions between semicolons prints `answer<TAB>theorem<TAB>statement` for each theorem that speaks of one of them: `false`, `true` when no input tried
contradicts it, or `undecidable`. Beside the code
as it ships, a `false` is an error of this file. -/

open Lean Meta

namespace Breaks

/-- The cells of an answer that are shown: the first few hold what a signer's small numbers can reach. -/
def shownCells : Nat := 32

/-- The numbers in `answer`, which has this type, with a flag as one or zero. -/
partial def plain (code : Name) (answer type : Expr) : MetaM (List String) := do
  let type ← whnf type
  if let some (_, fields) ← recordOf type then
    let parts ← fields.zipIdx.mapM fun (field, i) => plain code (.proj type.constName! i answer) field
    return parts.toList.flatten
  if let .forallE _ cell held _ := type then
    unless cell.isConstOf ``Int64 do throwError "{code} answers no number and no flag"
    let parts ← (List.range shownCells).mapM fun at_ => do plain code (mkApp answer (← mkAppM ``Int64.ofNat #[mkNatLit at_])).headBeta held
    return parts.flatten
  let number ← match type.getAppFn.constName with
    | ``Prod => return (← plain code (← mkAppM ``Prod.fst #[answer]) type.appFn!.appArg!) ++ (← plain code (← mkAppM ``Prod.snd #[answer]) type.appArg!)
    | ``Bool => mkAppM ``Bool.toNat #[answer]
    | ``Int64 => mkAppM ``Int64.toInt #[answer]
    | ``UInt64 => mkAppM ``UInt64.toNat #[answer]
    | ``BitVec => mkAppM ``BitVec.toNat #[answer]
    | ``Int | ``Nat => pure answer
    | _ => throwError "{code} answers no number and no flag"
  match Kernel.whnf (← getEnv) {} number with
    | .ok (.app sign size) => match Kernel.whnf (← getEnv) {} size with
      | .ok size => return [toString (mkApp sign size)]
      | _ => throwError "Lean cannot work out {code}"
    | .ok value => return [toString value]
    | _ => throwError "Lean cannot work out {code}"

/-- A value of this type from the first of the numbers, the types it took, and the numbers left. A record takes one for each field. -/
partial def named (type : Expr) (given : List Int) : MetaM (Expr × List String × List Int) := do
  if let some (made, fields) ← recordOf type then
    let (values, types, given) ← fields.foldlM (init := (#[], [], given)) fun (values, types, given) field => do
      let (value, type, given) ← named field given
      return (values.push value, types ++ type, given)
    return (mkAppN (mkConst made) values, types, given)
  let number :: given := given | throwError "the signature names too few values"
  sampleOwn type
  return (← mkAppOptM ``Sampled.near #[some type, none, some (toExpr number)], [if type.isForall then "cells" else toString type.getAppFn.constName], given)

/-- An answer that is a tree, a list or a text, as Lean writes it. -/
unsafe def written (answer : Expr) : MetaM String := do
  for name in (← inferType answer).getUsedConstants do
    if ownModule (← getEnv) name then discard <| liftCommandElabM (Elab.applyDerivingHandlers ``Repr #[name])
  let text ← evalExpr (List String) (← mkAppM ``List #[mkConst ``String]) (← mkListLit (mkConst ``String) [← mkAppM ``reprStr #[answer]])
  return " ".intercalate ((text.head!.splitOn "\n").map (·.trim))

/-- `types<TAB>answer` of a function of emitted IR: it runs on numbers and flags alone, from the empty memory. An address has no number that
a signer could write down, and a run that faults or hands back an address answers nothing. -/
partial def ranFor (code : Name) (types : List String) (given : Array Int) : MetaM String := do
  if let some type := types.find? (!["i1", "i64"].contains ·) then throwError "{code} takes a value of the type {type}, and only numbers and flags can be named"
  unless types.length == given.size do throwError "{code} takes {types.length} values, and the signature names {given.size}"
  let env ← getEnv
  let values ← (types.zip given.toList).mapM fun (type, one) => do
    let least : Int := if type == "i1" then 0 else -(2 ^ 63)
    unless least ≤ one && one < (if type == "i1" then 2 else 2 ^ 63) do throwError "{one} is no {type}"
    return mkApp (mkConst `LlvmSubset.Val.int) (toExpr one)
  let run ← mkAppM `LlvmSubset.runFn #[mkConst (code.getPrefix ++ `module), mkNatLit 128, mkConst code, ← mkListLit (mkConst `LlvmSubset.Val) values, mkConst `LlvmSubset.St.empty]
  let work := fun (one : Expr) => match Kernel.whnf env {} one with
    | .ok one => pure one
    | _ => throwError "Lean cannot work out {code}"
  let some (_, _, pair) := (← work run).app3? ``Except.ok | throwError "{code} runs into a fault"
  let answer ← work (← mkAppM ``Prod.fst #[pair])
  let shown ← match answer.getAppFnArgs with
    | (`LlvmSubset.Val.int, #[number]) => plain code number (mkConst ``Int)
    | (`LlvmSubset.Val.pair, #[number, flags]) => pure ((← plain code number (mkConst ``Int)) ++ (← marks work flags))
    | _ => throwError "{code} answers no number and no flag"
  return s!"{" ".intercalate types}\t{" ".intercalate shown}"
where
  marks (work : Expr → MetaM Expr) (flags : Expr) : MetaM (List String) := do
    let some (_, one, rest) := (← work flags).app3? ``List.cons | return []
    return (← plain code one (mkConst ``Bool)) ++ (← marks work rest)

/-- `types<TAB>answer` of the definition `code` for these numbers, one for each parameter, or for each field of a record. -/
unsafe def answered (code : Name) (given : Array Int) : MetaM String := do
  let info ← getConstInfo code
  if let some func := functionOf (← getEnv) code then
    if (← getEnv).contains `LlvmSubset.Module then
      let some types := signature (← getEnv) code.getPrefix ((func.getString!.drop 2).toNat!) | throwError "the names of {code.getPrefix} do not say what {code} takes"
      return ← ranFor code types given
  sampleSource code
  forallTelescope info.type fun parameters answers => do
    let mut values := #[]
    let mut types := []
    let mut rest := given.toList
    for parameter in parameters do
      let type := (← inferType parameter).replaceFVars (parameters.extract 0 values.size) values
      let (value, taken, left) ← named type rest
      values := values.push value
      types := types ++ taken
      rest := left
    unless rest.isEmpty do throwError "{code} takes {types.length} values, and the signature names {given.size}"
    let answer := mkAppN (mkConst code) values
    let shown ← if overTrees (← getEnv) code then written answer
      else pure (" ".intercalate (← plain code answer (answers.replaceFVars parameters values)))
    return s!"{" ".intercalate types}\t{shown}"

/-- Whether `code` is a shipped definition that answers something, so that it can be useless. -/
def answering (shipped : List Name) (code : Expr) : MetaM Bool := do
  let env ← getEnv
  let some name := code.constName? | return false
  unless (env.getModuleIdxFor? name).any fun index => shipped.contains (homeOf env index) do return false
  if env.isProjectionFn name || isMatcherCore env name || isAuxRecursor env name || isNoConfusion env name || (← isInstance name) ||
    !(env.find? name).any (· matches .defnInfo _ | .opaqueInfo _) then return false
  forallTelescopeReducing (← inferType code) fun _ answer => return !answer.isSort && !(← isProp answer)

/-- The shipped definitions that a statement names itself. -/
def spoken (shipped : List Name) (statement : Expr) : MetaM (List Expr) := do
  let found ← IO.mkRef ({} : Std.HashSet Expr)
  let order ← IO.mkRef []
  statement.forEach fun part => do
    if part.isConst && !(← found.get).contains part then
      found.modify (·.insert part)
      order.modify (part :: ·)
  (← order.get).filterM (answering shipped)

/-- Whether `name` is a definition of the proof files with shipped code behind it. Each answer is kept: the definitions of a large
file reach each other in more ways than there is time for. -/
partial def hides (shipped : List Name) (name : Name) : StateRefT (NameMap Bool) MetaM Bool := do
  if let some known := (← get).find? name then return known
  -- Until the answer is there: a definition that comes back to itself hides nothing by that.
  modify (·.insert name false)
  let env ← getEnv
  let theirs := (env.getModuleIdxFor? name).any fun index => shipped.contains (homeOf env index)
  let some (.defnInfo info) := env.find? name | return false
  if theirs || !ownModule env name then return false
  let hidden ← if (← spoken shipped info.value).isEmpty then info.value.getUsedConstants.anyM (hides shipped ·) else pure true
  modify (·.insert name hidden)
  return hidden

/-- A type of the proof files that names shipped code in one of its constructors, which nothing can spell out. -/
partial def buries (shipped : List Name) (names : List Name) (seen : NameSet := {}) : StateRefT (NameMap Bool) MetaM (Option Name) := do
  let env ← getEnv
  let name :: rest := names | return none
  let theirs := (env.getModuleIdxFor? name).any fun index => shipped.contains (homeOf env index)
  if seen.contains name || theirs || !ownModule env name then return ← buries shipped rest (seen.insert name)
  let within ← match env.find? name with
    | some (.inductInfo info) => info.ctors.mapM fun made => return (← getConstInfo made).type
    | some info => pure (info.type :: info.value?.toList)
    | none => pure []
  if (env.find? name) matches some (.inductInfo _) then
    if ← within.anyM fun part => return !(← spoken shipped part).isEmpty || (← part.getUsedConstants.anyM (hides shipped ·)) then return some name
  buries shipped (within.flatMap (·.getUsedConstants.toList) ++ rest) (seen.insert name)

/-- The statement with those definitions spelled out. -/
partial def spelledOut (shipped : List Name) (statement : Expr) : StateRefT (NameMap Bool) MetaM Expr := do
  let behind ← statement.getUsedConstants.filterM (hides shipped ·)
  if behind.isEmpty then return statement
  spelledOut shipped (← Core.betaReduce (← deltaExpand statement behind.contains))

/-- Mix number `mix` of `sizes`: which stand-in each definition gets. -/
def numbered (sizes mix : List Nat) : Nat := (sizes.zip mix).foldr (fun (size, one) later => one + size * later) 0

/-- How many mixes of one group are tried at most, fewer for a theorem about emitted IR, which takes Lean ten times as long, and how
many accepted ones are told. -/
def most (overIr : Bool) : Nat := if overIr then 20000 else 100000
def told : Nat := 3
/-- How many inputs the first mix gets that no sample showed to be wrong. A rule's flags and limits seldom all meet in 800. -/
def patient : Nat := 16000

/-- The mixes of one group, each as the way that every definition gets. All of them, when `most` allows it. Otherwise every mix of the
plain ones, or of the first few of them where even those are too many, each other one with the rest as it ships, and all definitions
with their answers to one sample. Nothing when two for each definition are too many. -/
def mixes (most : Nat) (all : List Ways) (group : List Nat) : Option (List (List Nat)) :=
  let every := fun (size : Ways → Nat) => all.zipIdx.foldr (init := [[]]) fun (ways, at_) later =>
    (if group.contains at_ then List.range (size ways) ++ [ways.all.length] else [ways.all.length]).flatMap fun one => later.map (one :: ·)
  let count := fun (size : Ways → Nat) => group.foldl (fun product at_ => product * ((all[at_]?.elim 0 size) + 1)) 1
  let where_ := fun (chosen : Nat → Ways → Nat) => all.zipIdx.map fun (ways, at_) => if group.contains at_ then chosen at_ ways else ways.all.length
  if count (·.all.length) ≤ most then every (·.all.length) else
    let fewer := [(·.plain), (min 4 ·.plain), (min 2 ·.plain)]
    (fewer.find? (count · ≤ most)).map fun few => every few ++
      (group.flatMap fun at_ => (List.range (all[at_]?.elim 0 (·.all.length))).map fun way => where_ fun one ways => if one == at_ then way else ways.all.length) ++
      ((List.range asks).map fun sample => where_ fun _ ways => ways.answers[sample]?.getD ways.all.length)

/-- The definitions of `all` in each part of a statement that has to hold by itself: a side of an `and`, with everything that is
assumed around it. -/
partial def parts (all : List Expr) (claim : Expr) (assumed : List Nat := []) : MetaM (List (List Nat)) := do
  let speaks := fun (one : Expr) => (List.range all.length).filter fun at_ => (one.find? (· == all[at_]!)).isSome
  forallTelescope claim.headBeta fun inputs body => do
    let around ← inputs.toList.mapM fun one => return speaks (← inferType one)
    let assumed := assumed ++ around.flatten
    match body with
    | .app (.app (.const ``And _) left) right => return (← parts all left assumed) ++ (← parts all right assumed)
    | .letE _ _ value body _ => parts all (body.instantiate1 value) assumed
    | _ => return [(assumed ++ speaks body).eraseDups]

/-- The parts that speak of a definition together. Useless code in one group changes nothing about another, so when a mix over several
groups is accepted, what it does to one of them is accepted alone. Every mix of each group is therefore every mix there is. -/
def groups (parts : List (List Nat)) : List (List Nat) :=
  parts.foldl (init := []) fun found part =>
    let (near, far) := found.partition fun group => group.any part.contains
    (part ++ near.flatten).eraseDups :: far

/-- A statement in which each shipped definition that it names is one of its stand-ins, or itself. -/
structure Mixed where
  /-- The definitions, each with its stand-ins. -/
  all : List (Expr × Ways)
  /-- `fun mix seed => decide (the statement for this mix and the inputs of this seed)`. -/
  test : Expr
  /-- The same for Lean's compiler, which picks each stand-in by a definition of its own. Written out, one closure can hold more
  values than Lean has room for in one. -/
  swift : Expr
  /-- Whether the test says all that the statement says. -/
  whole : Bool
  /-- Which of the definitions can be useless together. -/
  groups : List (List Nat)
  /-- The statement with the module of emitted IR spelled out. -/
  statement : Expr

/-- What a function answers for some of its inputs, and what it got: each is `fun inputs => value`. -/
structure Ran where
  given : List Expr
  answer : Expr
  /-- `fun inputs => number`, for a number written down. -/
  always : Int → Expr
  /-- Whether the answer is an address. -/
  points : Bool

/-- What `running` said of each function so far. It is asked once and not again for every theorem. -/
abbrev Known := IO.Ref (NameMap (List Ran))

/-- What a function answers, for every input it can get: each flag is tried both ways, and any other number and any address stays a
variable. Nothing when the names do not say its inputs, or when Lean cannot say what it answers. -/
def running (env : Environment) (code name : Name) (types : List String) (wanted : Nat) : MetaM (List Ran) := do
  let flags := types.countP (· == "i1")
  if types.length != wanted || flags > 6 then return []
  let number := fun (one : Expr) => mkApp (mkConst `LlvmSubset.Val.int) one
  let kind := fun (type : String) => if ["i1", "i64"].contains type then mkConst ``Int else mkConst `LlvmSubset.Val
  withLocalDeclsD (types.toArray.zipIdx.map fun (type, i) => (Name.mkSimple s!"input{i}", fun _ => pure (kind type))) fun inputs => do
    let ran ← (List.range (2 ^ flags)).mapM fun bits => do
      let (given, _) := types.zip inputs.toList |>.foldl (init := (#[], bits)) fun (given, bits) (type, input) =>
        if type == "i1" then (given.push (number (toExpr (Int.ofNat (bits % 2)))), bits / 2)
        else (given.push (if type == "i64" then number input else input), bits)
      let listed ← mkListLit (mkConst `LlvmSubset.Val) given.toList
      let .ok said := Kernel.whnf env (← getLCtx) (← mkAppM `LlvmSubset.runFn #[mkConst code, mkNatLit 128, mkConst name, listed, mkConst `LlvmSubset.St.empty]) | return none
      let some (_, _, pair) := said.app3? ``Except.ok | return none
      let .ok answer := Kernel.whnf env (← getLCtx) (← mkAppM ``Prod.fst #[pair]) | return none
      let always := fun (one : Int) => types.foldr (fun type body => .lam `input (kind type) body .default) (number (toExpr one))
      return some { given := ← given.toList.mapM (mkLambdaFVars inputs ·), answer := ← mkLambdaFVars inputs answer, always, points := answer.isAppOf `LlvmSubset.Val.ptr }
    return (ran.mapM id).getD []

/-- The functions of a module of emitted IR that a statement names, each with its useless stand-ins, and the statement with the
module spelled out, so that every call of one gets the stand-in. The module numbers its functions: `fn3` beside `name := 3`. -/
partial def emitted (shipped : List Name) (statement : Expr) (known : Known) (reached : List Name := statement.getUsedConstants.toList) : MetaM (Option (Expr × List (Expr × Ways))) := do
  let env ← getEnv
  let some code := reached.find? fun name => shipped.contains name.getPrefix && (env.find? name).any (·.type.isConstOf `LlvmSubset.Module) | return none
  let named := reached.filter fun name => name.getPrefix == code.getPrefix && (env.find? name).any (·.type.isConstOf ``Nat)
  -- The numbers of the functions that the statement names and its own, and not those of the rest of the module.
  let funcs := named.filterMap (functionOf env)
  let (_, _, found) ← (do funcs.forM fun one => writes shipped (mkConst one)
                          writes shipped statement).run ((({} : NameSet).insert code), {})
  let numbers := (junk ++ found.numbers.reverse).eraseDups
  sampleNumbers (found.numbers.reverse.eraseDups.take ints.size)
  let all ← named.filterMapM fun name => do
    let .ok (.lit (.natVal at_)) := Kernel.whnf env {} (mkConst name) | throwError "{name} has no number"
    -- A function of the operating system has a number and no code here: nothing of it is shipped, so nothing of it is useless.
    unless env.contains (code.getPrefix ++ Name.mkSimple s!"fn{at_}") do return none
    let func := mkConst (code.getPrefix ++ Name.mkSimple s!"fn{at_}")
    let part := fun (field : Name) (one : Expr) => return (← reduceProj? (← whnf (← mkAppM field #[one]))).getD (← whnf (← mkAppM field #[one]))
    let first ← mkAppM ``List.head? #[← part `LlvmSubset.Func.blocks func]
    let some (_, block) := (← whnf first).app2? ``Option.some | throwError "{name} has no block"
    let parameters ← part `LlvmSubset.Block.params block
    let ends := fun (label : String) (body answer : Expr) => do
      let block ← mkAppM `LlvmSubset.Block.mk #[parameters, body, ← mkAppM `LlvmSubset.Term.ret #[answer]]
      return (label, ← mkAppM `LlvmSubset.Func.mk #[← mkListLit (← inferType block) [block]])
    let type := mkConst `LlvmSubset.Instr
    let number := mkNatLit 1000000
    -- A stand-in that answers what the function answers, whatever it is given, is the same code and no useless one. That is certain
    -- when the function is one number written down, and when `running` says what it answers to every input.
    let written := (← names (← part `LlvmSubset.Block.body block)).toArray
    let single := if (← names (← part `LlvmSubset.Func.blocks func)).length == 1 && written.size == 1 then
      (written[0]!.app2? `LlvmSubset.Instr.const).map (·.2) else none
    let inputs ← names parameters
    let ran ← if let some ran := (← known.get).find? name then pure ran else
      running env code name ((signature env code.getPrefix at_).getD []) inputs.length
    known.modify (·.insert name ran)
    let same := fun (one : Ran → Expr) => !ran.isEmpty && ran.all fun run => (Kernel.isDefEq env {} run.answer (one run)).toOption == some true
    let writtenDown := fun (number : Int) => single.any fun it => (Kernel.isDefEq env {} it (toExpr number)).toOption == some true
    let fixed ← (numbers.filter fun one => !writtenDown one && !same (·.always one)).mapM fun one => do
      ends (toString one) (← mkListLit type [← mkAppM `LlvmSubset.Instr.const #[number, toExpr one]]) (← mkAppM ``Option.some #[number])
    -- What answers an address hands back no plain number that it got: such code does not compile.
    let same ← (inputs.zipIdx.filter fun (_, i) => !ran.any (·.points) && !same fun run => run.given.getD i (run.always 0)).mapM fun (one, i) => do
      ends s!"its input {i + 1}" (← mkListLit type []) (← mkAppM ``Option.some #[one])
    -- "If the run ends, then" says nothing of a function that never ends well: this one stops as soon as it is called.
    let stops ← mkAppM `LlvmSubset.Func.mk #[← mkListLit (← inferType block) []]
    let (plain, others) := fixed.partition fun (label, _) => junk.any (toString · == label)
    return some (func, (plain, ("a crash on entry", stops) :: others), same, name)
  let statement := (← deltaExpand statement (· == code)).headBeta
  return some (statement, all.map fun (func, (plain, others), same, name) =>
    (func, { all := (plain ++ same ++ others).map fun (label, one) => (s!"{name.getString!} := {label}", one), plain := (plain ++ same).length }))
where
  names (list : Expr) : MetaM (List Expr) := do
    let some (_, one, rest) := (← whnf list).app3? ``List.cons | return []
    return (← whnf one) :: (← names rest)

/-- The same for a statement that comes to the code only through definitions of the proof files that call themselves, so that nothing can
spell them out: they are compiled again, with the stand-ins in them. The kernel cannot run those, so the answer is that of compiled code. -/
def behindWords (shipped : List Name) (statement : Expr) (known : Known) : MetaM (Option Mixed) := do
  let env ← getEnv
  let reached := (MutantKit.Useless.reachedCode env shipped statement.getUsedConstants.toList).toList
  let some (_, all) ← emitted shipped statement known reached | return none
  let some (test, whole) ← computed #[] statement | return none
  let changed : NameSet := all.foldl (fun found (code, _) => found.insert code.constName!) {}
  let copied ← MutantKit.Useless.between env test.getUsedConstants.toList changed
  if all.isEmpty || copied.isEmpty then return none
  withLocalDeclD `mix (mkConst ``Nat) fun mix => do
    let (_, data) ← all.foldlM (init := (mix, ({} : NameMap Expr))) fun (left, data) (code, ways) => do
      let size := mkNatLit (ways.all.length + 1)
      let type ← inferType code
      let one ← mkAppOptM ``List.getD #[some type, some (← mkListLit type (ways.all.map (·.2))), some (← mkAppM ``HMod.hMod #[left, size]), some code]
      return (← mkAppM ``HDiv.hDiv #[left, size], data.insert code.constName! one)
    let data ← data.foldlM (init := ({} : NameMap Expr)) fun found name one => return found.insert name (← mkLambdaFVars #[mix] one)
    MutantKit.Useless.compileCopies copied data #[]
    let swift ← mkLambdaFVars #[mix] (guarded (MutantKit.Useless.renamed copied mix (mkNatLit MutantKit.Useless.fuel) test))
    return some { all, test := swift, swift, whole, groups := [List.range all.length], statement }

def mixing (shipped : List Name) (statement : Expr) (known : Known) (idle : List Expr := []) : MetaM (Option Mixed) := do
  -- Before anything is sampled: the first sampler of a type is the one that stays.
  let named := (← spoken shipped statement).map (·.constName!)
  named.forM (sampleSource · named)
  let (statement, all, apart) ← match ← emitted shipped statement known with
    -- The functions of a module call each other, so all of them are one group.
    | some (statement, all) =>
      let all := all.filter (!idle.contains ·.1)
      pure (statement, all, [List.range all.length])
    | none =>
      let all ← (← spoken shipped statement).mapM fun code => do
        let ways ← standIns shipped (← writtenFor shipped statement code) code
        return (code, { ways with all := ways.all.map fun (name, one) => (s!"{fullName code.constName!} := {name}", one) })
      pure (statement, all, groups (← parts (all.map (·.1)) statement))
  withLocalDeclD `mix (mkConst ``Nat) fun mix => do
    let (_, stand) ← all.foldlM (init := (mix, [])) fun (left, stand) (code, ways) => do
      let size := mkNatLit (ways.all.length + 1)
      let type ← inferType code
      let one ← mkAppOptM ``List.getD #[some type, some (← mkListLit type (ways.all.map (·.2))), some (← mkAppM ``HMod.hMod #[left, size]), some code]
      return (← mkAppM ``HDiv.hDiv #[left, size], (code, one) :: stand)
    let junked := statement.replace fun part => (stand.find? (·.1 == part)).map (·.2)
    (← computed #[] junked).mapM fun (test, whole) => do
      -- Code over trees is compiled again with everything that it calls, and nothing has to be picked for it.
      let env ← getEnv
      let picks ← (if all.any (overTrees env ·.1.constName!) then [] else stand).filterMapM fun (_, one) => observing? do
        let name ← mkFreshUserName `pick
        let value ← mkLambdaFVars #[mix] (guarded one)
        addAndCompile (.defnDecl { name, levelParams := [], type := ← inferType value, value, hints := .abbrev, safety := .safe })
        return (one, mkApp (mkConst name) mix)
      let swift ← mkLambdaFVars #[mix] (guarded (test.replace fun part => (picks.find? (·.1 == part)).map (·.2)))
      return { all, test := ← mkLambdaFVars #[mix] test, swift, whole, groups := apart, statement }

/-- The mixes that Lean's kernel does not find wrong at the input that compiled code names. It takes many at a time, those with the
same input together, because it works out an input once for all of them. Past `confirmed` mixes it takes every second, third or later
one: the rest is what Lean's compiled code says. -/
def unconfirmed (env : Environment) (test : Expr) (shown : List (Nat × Nat)) (confirmed : Nat) : List Nat :=
  let shown := (shown.zipIdx.filter fun (_, at_) => at_ % (shown.length / confirmed + 1) == 0).map (·.1)
  let bySeed := shown.foldl (init := ({} : Std.HashMap Nat (List Nat))) fun held (mix, seed) => held.insert seed (mix :: held.getD seed [])
  bySeed.toList.flatMap fun (seed, mixes) => ((List.range (mixes.length / batch + 1)).map fun at_ => (mixes.drop (at_ * batch)).take batch).flatMap fun some_ =>
    let wrong := fun mix => mkApp (mkConst ``Bool.not) (mkApp2 test (mkNatLit mix) (mkNatLit seed))
    if holds env (some_.foldl (fun rest mix => mkApp2 (mkConst ``Bool.and) (wrong mix) rest) (mkConst ``Bool.true)) then []
    else some_.filter fun mix => !holds env (wrong mix)
where
  batch := 200
  holds (env : Environment) (claim : Expr) : Bool := match Kernel.whnf env {} claim with
    | .ok (.const ``Bool.true _) => true
    | _ => false

/-- Whether a statement about emitted IR never runs the function `code`: everything that it works out comes out the same when that
function has no body, which stops every run that comes to it. That the statement still holds is not enough: "if the run ends, then" holds
of code that always stops. -/
partial def neverRuns (statement code : Expr) : MetaM Bool := do
  let bare ← mkAppM `LlvmSubset.Func.mk #[← mkListLit (mkConst `LlvmSubset.Block) []]
  let without := fun (one : Expr) => one.replace fun part => if part == code then some bare else none
  let env ← getEnv
  let results ← (worked statement code).run' #[]
  results.allM fun one => return (← observing? do
    let same ← mkDecide (← mkEq one (without one))
    return !same.hasFVar && (Kernel.whnf env {} same).toOption.any (·.isConstOf ``Bool.true)).getD false
where
  /-- The largest parts of `term` that hold `code` and stand for a value, not for a claim. -/
  worked (term code : Expr) : StateT (Array Expr) MetaM (Array Expr) := do
    visit code term
    get
  visit (code : Expr) (term : Expr) : StateT (Array Expr) MetaM Unit := do
    if (term.find? (· == code)).isNone then return
    match term with
    | .mdata _ inner => visit code inner
    | .forallE name type body info | .lam name type body info =>
      visit code type
      withLocalDecl name info type fun one => visit code (body.instantiate1 one)
    | .letE _ _ value body _ => visit code (body.instantiate1 value)
    | _ =>
      if ← isProp term then term.withApp fun _ parts => parts.forM (visit code)
      else modify (·.push term)

/-- What `accepted` says once the test is there: `run` is the compiled one, and nothing where Lean could not compile it. `again` asks
once more without the definitions that the theorem never runs. A `brief` one stops at the first copy that makes the theorem fall: any but
one that takes one side of a branch, which can be the code itself. -/
unsafe def weighed (shipped : List Name) (statement : Expr) (count : IO.Ref (Nat × Nat)) (idle : List Expr) (again : List Expr → MetaM (List (String × String))) (chosen : Mixed) (wanted : List (List Nat)) (trees brief : Bool) (env : Environment) (run : Option (Nat → Nat → Bool)) : MetaM (List (String × String)) := do
  let { all, test, whole, statement := inside, .. } := chosen
  let sizes := all.map (·.2.all.length + 1)
  let overIr := (← getEnv).contains `LlvmSubset.Module
  let label := fun mix => ", ".intercalate ((all.zip (digits sizes mix)).filterMap fun ((_, ways), at_) => ways.all[at_]?.map (·.1))
  let kernel := fun mix seed => holdsAt env (mkApp test (mkNatLit mix)) seed == some false
  -- Compiled code finds the input ten times as fast, and the kernel has the last word on it.
  let said := fun mix seed => run.any (!· mix seed)
  -- A statement without an input says the same for every one of them.
  let last := if !(test.beta #[mkNatLit 0]).isLambda || (test.beta #[mkNatLit 0]).bindingBody!.hasLooseBVars then (if overIr then samples else patient) else 1
  let mut found := []
  -- What compiled code says makes a mix wrong, and the kernel has yet to confirm.
  let mut shown := []
  -- An input that showed one mix to be wrong often shows the next one, so it goes first.
  let mut caught := []
  let tried := (wanted.filter fun mix => mix != all.map (·.2.all.length)).map (numbered sizes)
  if tried.isEmpty then return [("no useless version differs from what ships", "undecidable")]
  count.set (tried.length, 0)
  let mut left := tried.length
  let stop := (← IO.monoMsNow) + limit
  for mix in tried do
    if found.length ≥ told || brief && found.any (fun (mix, _) => (mix.splitOn "one side of its branches").length == 1) then
      let (made, wrong) ← count.get
      count.set (made - left, wrong)
      break
    left := left - 1
    if found.isEmpty && (← IO.monoMsNow) > stop then return [(s!"{shown.length} of {tried.length} mixes caught, then the time was up", "undecidable")]
    let inputs := caught ++ List.range (if trees && !overIr then 50000 else if found.isEmpty then last else min last samples)
    let fast := inputs.find? (said mix)
    let seed := if trees || fast.isSome then fast else (if run.isNone then inputs else inputs.take 64).find? (kernel mix)
    match seed with
    | some seed =>
      count.modify fun (made, wrong) => (made, wrong + 1)
      caught := (seed :: caught.erase seed).take 40
      if fast.isSome then shown := (mix, seed) :: shown
    | none =>
      let changed := (all.zip (digits sizes mix)).filterMap fun ((code, ways), at_) => ways.all[at_]?.map (code, ·.2)
      -- Alone, a copy that takes one side of a branch can be what ships.
      let same ← if let [(code, copy)] := changed then if code.isConst then answersTheSame shipped code copy else pure false else pure false
      -- A function that only a helper of the proof files names, for other theorems, and that this one never runs, is not what it is
      -- about. The functions that it names itself always are.
      if overIr && !same then
        let own := statement.getUsedConstants.toList.filterMap fun name => if shipped.contains name.getPrefix then functionOf env name else none
        let helpers := changed.filterMap fun (code, _) => if own.isEmpty || code.constName?.any own.contains then none else some code
        for code in helpers do
          if ← neverRuns inside code then return ← again (code :: idle)
      if same then count.modify fun (made, wrong) => (made - 1, wrong) -- the same code is no break
      else found := (label mix, if whole then "true" else "undecidable") :: found
  -- Nothing rests on compiled code alone. When a mix is accepted the theorem falls anyway.
  if !trees && found.isEmpty then
    -- Emitted IR is run in whole numbers, where compiled code has no word of 64 bits to get wrong, and the kernel takes long over it.
    for mix in unconfirmed env test shown (if overIr then 40 else 2000) do
      unless (List.range last).any (kernel mix) do found := (label mix, if whole then "true" else "undecidable") :: found
  return if found.isEmpty then [(s!"{tried.length} mixes", "false")] else found.reverse

/-- Whether `statement`, spelled out, holds what Lean writes to show that a recursion ends. That is no code: neither compiled nor run. -/
def recurs (statement : Expr) : Bool := statement.getUsedConstants.any fun
  | .str _ last => ["brecOn", "rec", "fix", "binductionOn"].contains last
  | _ => false

/-- [PROVER-JOINT] What one theorem accepts when any of the shipped definitions that it names are useless, each in a way of its
own: `mix<TAB>answer`. Definitions of the proof files that hide shipped code are spelled out, unless Lean can only decide the
statement as it is written. `count` gets how many mixes were made, and how many of them an input showed to be wrong. -/
unsafe def accepted (shipped : List Name) (statement : Expr) (count : IO.Ref (Nat × Nat)) (known : Known) (brief : Bool) (idle : List Expr := []) : MetaM (List (String × String)) := do
  sampleRuns
  let (buried, hidden) ← (buries shipped statement.getUsedConstants.toList).run {}
  if let some name := buried then return [(s!"{name} names shipped code out of sight", "undecidable")]
  let env ← getEnv
  let out ← (spelledOut shipped statement).run' hidden
  let first ← if recurs out then pure none else mixing shipped out known idle
  if first.isNone || first.any (·.all.isEmpty) then
    if let some chosen ← behindWords shipped statement known then
      let some wanted := chosen.groups.mapM (mixes (most true) (chosen.all.map (·.2)) ·) | return [("too many ways to be useless together to try them all", "undecidable")]
      return ← within (← mkArrow (mkConst ``Nat) (← mkArrow (mkConst ``Nat) (mkConst ``Bool))) [chosen.swift] true
        (weighed shipped statement count idle (fun _ => return [("any", "undecidable")]) chosen wanted.flatten true brief env)
  let some first := first | return [("any", "undecidable")]
  let mut chosen := first
  unless chosen.whole do
    if let some written ← mixing shipped statement known idle then
      if written.whole && !written.all.isEmpty then chosen := written
  let { all, swift, groups, .. } := chosen
  if all.isEmpty then return [("any", "undecidable")]
  let overIr := (← getEnv).contains `LlvmSubset.Module
  let some wanted := groups.mapM (mixes (most overIr) (all.map (·.2)) ·)
    | return [(s!"too many ways to be useless together to try them all: {all.map (·.2.plain)}", "undecidable")]
  let env ← getEnv
  let trees := all.any (overTrees env ·.1.constName!)
  let compiled ← if trees then compiledAgain [swift] else pure [swift]
  let work := weighed shipped statement count idle (fun idle => accepted shipped statement count known brief idle) chosen wanted.flatten trees brief env
  within (← mkArrow (mkConst ``Nat) (← mkArrow (mkConst ``Nat) (mkConst ``Bool))) compiled (trees || overIr) work

/-- Asks about one broken copy after another, because Lean takes longer to start than to answer. Code over trees is run and may
never end, so its file stays in memory, and the next copy is for another Lean. -/
unsafe def many (module : Name) (sound : List String) : IO Unit := do
  let shipped ← searchPathRef.get
  for line in (← (← IO.getStdin).readToEnd).splitOn "\n" do
    let folder :: label :: names :: _ := line.splitOn "\t" | continue
    searchPathRef.set (⟨folder⟩ :: shipped)
    let codes := definitions names
    let (said, env) ← beside module (run #[] module codes sound)
    IO.FS.writeFile (⟨folder⟩ / "answers") (String.join (said.map fun one => s!"{label.replace "/" "\t"}\t{one}\n"))
    if codes.any (overTrees env) then return
    env.freeRegions

end Breaks

/-- With `--near INPUT` the numbers of INPUT are tried in every place, and no sample. `--answer INPUT MODULE DEFINITION` says
what the definition answers. `--many MODULE THEOREM...` reads `folder<TAB>definition/break<TAB>definitions` on each line, and
writes what the theorems say of the code in that folder to its file `answers`. `--mixes full|brief MODULE SHIPPED_MODULES THEOREM...` prints
the mixes of useless answers that each theorem accepts, all of them or enough for a verdict, on lines like those of a break of several definitions at once. Beside them, on
standard error, `asked<TAB>theorem` when it starts on one and `breaks<TAB>theorem<TAB>made<TAB>caught<TAB>time` when it is done with it. -/
unsafe def main (args : List String) : IO UInt32 := do
  initSearchPath (← findSysroot)
  enableInitializersExecution
  if let "--many" :: module :: sound := args then
    Breaks.many module.toName sound
    IO.Process.exit 0
  if let "--mixes" :: how :: module :: shipped :: sound := args then
    let shown := fun (name : Name) => (privateToUserName name).toString (escape := false)
    discard <| Breaks.beside module.toName do
      let env ← getEnv
      let known ← IO.mkRef ({} : NameMap (List Breaks.Ran))
      -- Once for the file: each theorem starts from the environment that is here now.
      Breaks.sampleRuns
      let since ← IO.mkRef (← IO.monoMsNow)
      discard <| IO.asTask (prio := .dedicated) (Breaks.watch since)
      for name in env.header.moduleData[(env.getModuleIdx? module.toName).get!.toNat]!.constNames do
        let some (.thmInfo info) := env.find? name | continue
        unless sound.contains (shown name) do continue
        let count ← IO.mkRef (0, 0)
        since.set (← IO.monoMsNow)
        IO.eprintln s!"asked\t{shown name}"
        for (mix, answer) in ← (tryCatchRuntimeEx (withoutModifyingEnv <| Breaks.accepted (Breaks.definitions shipped) info.type count known (how == "brief")) fun e => return [(s!"any: {← e.toMessageData.toString}", "undecidable")]) do
          IO.println s!"together\t{mix.replace "\n" " "}\t{answer}\t{shown name}\t{(toString (← ppExpr info.type)).replace "\n" " "}"
        let (made, wrong) ← count.get
        IO.eprintln s!"breaks\t{shown name}\t{made}\t{wrong}\t{(← IO.monoMsNow) - (← since.get)} ms"
        (← IO.getStdout).flush
      return []
    IO.Process.exit 0
  let (how, input, args) := match args with
    | "--near" :: input :: rest => ("near", input, rest)
    | "--answer" :: input :: rest => ("answer", input, rest)
    | rest => ("", "", rest)
  let module :: code :: sound := args | IO.eprintln "usage: Breaks.lean [--near INPUT | --answer INPUT] <module> <definition> <theorem>..."; return 2
  let some given := Breaks.numbers input | IO.eprintln s!"{input} is no list of numbers and flags"; return 2
  if how == "near" && given.isEmpty then IO.eprintln "no input to try"; return 2
  let work := if how == "answer" then return [← Breaks.answered code.toName given]
    else Breaks.run given module.toName (Breaks.definitions code) sound
  (← Breaks.beside module.toName work).1.forM IO.println
  (← IO.getStdout).flush
  -- Lean would wait here for a search in broken code that never ends.
  IO.Process.exit 0
