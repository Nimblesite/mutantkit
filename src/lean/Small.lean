import Edits
import Useless
/-!
# What the theorems of a file say of code with one small thing changed in it [OPERATOR-KINDS] [PROVER-FAMILY]

`lean --run Small.lean full|brief <proof module> <code module>[;<code module>...] <theorem>...`, with the theorems that every other check
let pass. Useless code is wrong nearly everywhere. A theorem about a remainder notices that, and holds for a price that is two too
high. So every definition that these theorems reach is changed in one place at a time: an operator, a number, a condition, an input,
a step left out. Each statement is computed for each change. It is caught when an input makes a statement false that is true of the
shipped code.

* `SMALL<TAB>theorem<TAB>made<TAB>caught`: the changes in the code that this theorem reaches, and those that it notices by itself;
* `LETS<TAB>theorem<TAB>definition<TAB>change<TAB>who`: one that it holds for, and the theorem that catches it;
* `THROUGH<TAB>theorem<TAB>definition<TAB>change`: nobody catches it, and an input shows that the code answers something else;
* `ALIKE<TAB>definition<TAB>change<TAB>how`: nobody catches it, and no input that was tried tells it from the shipped code.

With `brief` a change that one theorem caught is not tried on the next.
-/
open Lean Meta

namespace MutantKit.Useless

/-- One small change: number `at_` of the file, in the definition `home`. -/
structure Change where
  at_ : Nat
  home : Name
  label : String
  /-- The changed definition, when a proof can be asked whether it is the same. -/
  value : Option Expr

/-- How deep a changed copy may call itself before what ships answers for it: a change can make a recursion endless. -/
def fuel : Nat := 40

/-- How many inputs each change gets at least, how many at most, and the milliseconds past which it gets no more than it has to. -/
def fewest : Nat := 400
def tries : Nat := 4000
def patience : Nat := 100

/-- The expression with nothing left of its proofs but what they show. A proof about the shipped code need not fit the changed one, and
no proof runs. -/
def withoutProofs (e : Expr) : MetaM Expr :=
  Meta.transform e (pre := fun part => do
    if part.isLit || part.isBVar || part.isFVar || part.isSort then return .done part
    if ← isProof part then return .done (mkApp (mkConst ``lcProof) (← inferType part)) else return .continue)

/-- Every shipped definition that runs when `names` do. A function of emitted IR calls the others by their numbers, so a statement
reaches those that it names and those that they call, and not the rest of the module. -/
partial def reachedCode (env : Environment) (shipped : List Name) (names : List Name) (seen : NameSet := {}) : NameSet :=
  match names with
  | [] => seen
  | name :: rest =>
    if seen.contains name || !Breaks.ownModule env name then reachedCode env shipped rest seen else
      -- What Lean writes to show that a recursion ends is no code: the body that calls itself is.
      match env.find? (Compiler.mkUnsafeRecName name) <|> env.find? name with
      | some (.defnInfo info) =>
        if info.type.isConstOf `LlvmSubset.Module then reachedCode env shipped rest (seen.insert name) else
        if let some func := Breaks.functionOf env name then reachedCode env shipped (func :: rest) (seen.insert name) else
          let calls := (Breaks.called info.value).map fun at_ => name.getPrefix ++ Name.mkSimple s!"fn{at_}"
          reachedCode env shipped (calls ++ (info.value.getUsedConstants.toList.map fun one => (Compiler.isUnsafeRecName? one).getD one) ++ rest) (seen.insert name)
      | _ => reachedCode env shipped rest (seen.insert name)

/-- Whether a definition is data of the machine that runs compiled code, and not a function of a source. -/
def isData (info : DefinitionVal) : Bool := info.type.isConstOf `LlvmSubset.Func

/-- The changes in one definition of a source. Of a recursion Lean keeps the body that calls itself, and that is the one changed. -/
def changesOf (info : DefinitionVal) : MetaM (Array (String × Expr)) := do
  lambdaTelescope (withoutLets (← withoutProofs info.value)) fun xs body => do
    let mut out : Array (String × Expr) := #[]
    for edit in ← editsOf body do
      let some whole ← quietly (do
        let whole ← mkLambdaFVars xs (← refit edit.value)
        return if ← isTypeCorrect whole then some whole else none) | continue
      if whole != info.value && !out.any (·.2 == whole) then out := out.push ((edit.label.replace "\n" " ").replace "\t" " ", whole)
    return out

/-- Picks what change `at_` puts in the place of `kept`, when it is the one that is asked for. -/
def picked (asked : Expr) (at_ : Nat) (type changed kept : Expr) : Expr :=
  mkApp4 (mkConst ``cond [1]) type (mkApp2 (mkConst ``Nat.beq) asked (mkNatLit at_)) changed kept

/-- Data with every small change of it inside, each behind its number: a number one higher or lower, another word of the same kind, two
neighbours that change places, an entry of a list left out. A module of emitted IR is too long to be written out once for each. -/
partial def dataChanges (asked e : Expr) : StateRefT (Nat × Array (Nat × String)) MetaM Expr := do
  let type ← inferType e
  let number := (← getNatValue? e).map Int.ofNat <|> (← getIntValue? e)
  if let some n := number then
    let isNat := type.isConstOf ``Nat
    let others := [n + 1, n - 1].filter fun one => !isNat || one ≥ 0
    return ← others.foldlM (init := e) fun kept one => do
      choice type kept s!"{n} -> {one}" (if isNat then mkNatLit one.toNat else toExpr one)
  let head := e.getAppFn
  let some name := head.constName? | return e
  let some (.ctorInfo made) := (← getEnv).find? name | return e
  let args := e.getAppArgs
  if args.isEmpty then
    let words := (← getConstInfoInduct made.induct).ctors
    let plain ← words.filterM fun one => return one != name && !(← getConstInfo one).type.isForall
    return ← (if plain.length > 16 then plain.take 2 else plain).foldlM (init := e) fun kept one =>
      choice type kept s!"{name.getString!} -> {one.getString!}" (mkConst one head.constLevels!)
  let shown := (toString (← ppExpr e)).replace "\n" " " |>.take 80
  let mut new := args
  for i in [made.numParams:args.size] do new := new.set! i (← dataChanges asked args[i]!)
  let mut out := mkAppN head new
  if name == ``List.cons then return ← choice type out s!"without {shown}" args[2]!
  for i in [made.numParams:args.size - 1] do
    if args[i]! != args[i + 1]! && (← inferType args[i]!) == (← inferType args[i + 1]!) then
      out ← choice type out s!"{shown} with inputs {i + 1} and {i + 2} swapped" (mkAppN head ((args.set! i args[i + 1]!).set! (i + 1) args[i]!))
  return out
where
  choice (type kept : Expr) (label : String) (changed : Expr) : StateRefT (Nat × Array (Nat × String)) MetaM Expr := do
    let (at_, _) ← get
    modify fun (_, all) => (at_ + 1, all.push (at_, label.replace "\t" " "))
    return picked asked at_ type changed kept

/-- The copy of a definition that takes the number of a change and how deep it may still go. -/
def copyOf (name : Name) : Name := `changed ++ name

/-- `e` with each definition of `copied` replaced by its copy. -/
def renamed (copied : NameSet) (asked left e : Expr) : Expr :=
  e.replace fun
    | .const name levels =>
      let name := (Compiler.isUnsafeRecName? name).getD name
      if copied.contains name then some (mkApp2 (.const (copyOf name) levels) asked left) else none
    | _ => none

/-- Every definition of the proof files and the code between `names` and the `changed` definitions, those included. -/
partial def between (env : Environment) (names : List Name) (changed : NameSet) : MetaM NameSet := do
  let mut uses : Std.HashMap Name (List Name) := {}
  let mut open_ := names
  repeat
    let name :: rest := open_ | break
    open_ := rest
    if uses.contains name then continue
    let some info ← Breaks.body env name | uses := uses.insert name []; continue
    let used := (info.value.getUsedConstants.map fun one => (Compiler.isUnsafeRecName? one).getD one).toList
    uses := uses.insert name used
    open_ := used ++ open_
  let mut callers : Std.HashMap Name (List Name) := {}
  for (name, used) in uses do for one in used do callers := callers.insert one (name :: callers.getD one [])
  let mut found : NameSet := {}
  open_ := changed.toList.filter uses.contains
  repeat
    let name :: rest := open_ | break
    open_ := rest
    if found.contains name then continue
    found := found.insert name
    open_ := callers.getD name [] ++ open_
  return found

/-- Compiles a copy of each definition of `copied` that has all `changes` in it. -/
def compileCopies (copied : NameSet) (data : NameMap Expr) (changes : Array Change) : MetaM Unit := do
  let env ← getEnv
  let all := copied.toList.map copyOf
  let nat := mkConst ``Nat
  let mut copies := []
  for name in copied do
    let some info ← Breaks.body env name | continue
    let about := changes.filter (·.home == name)
    let made := fun (name : Name) (type value : Expr) =>
      { info with name, type, value, safety := .unsafe, hints := .opaque, all : DefinitionVal }
    let around := fun (work : Expr → Expr → MetaM Expr) => withLocalDeclD `asked nat fun asked => withLocalDeclD `left nat fun left => do
      mkLambdaFVars #[asked, left] (← work asked left)
    let type ← mkArrow nat (← mkArrow nat info.type)
    if let some value := data.find? name then
      copies := made (copyOf name) type (← around fun asked _ => pure (value.beta #[asked])) :: copies
      continue
    for change in about do
      let some value := change.value | continue
      copies := made (copyOf name |>.num change.at_) type
        (← around fun asked left => pure (renamed copied asked (mkApp (mkConst ``Nat.pred) left) value)) :: copies
    let levels := info.levelParams.map mkLevelParam
    let value ← around fun asked left => lambdaTelescope info.value fun xs body => do
      let answers ← inferType body
      let level ← getLevel answers
      let kept := renamed copied asked (mkApp (mkConst ``Nat.pred) left) body
      let changed ← about.foldlM (init := kept) fun rest change => do
        return mkApp4 (mkConst ``cond [level]) answers (mkApp2 (mkConst ``Nat.beq) asked (mkNatLit change.at_))
          (mkAppN (mkApp2 (.const (copyOf name |>.num change.at_) levels) asked left) xs) rest
      mkLambdaFVars xs (mkApp4 (mkConst ``cond [level]) answers (mkApp2 (mkConst ``Nat.beq) left (mkNatLit 0)) (mkAppN (.const name levels) xs) changed)
    copies := made (copyOf name) type value :: copies
  let names := copies.map (·.name)
  withOptions (debug.skipKernelTC.set · true) do addAndCompile (.mutualDefnDecl (copies.map fun one => { one with all := names, value := Breaks.guarded one.value }))

/-- `fun change => [fun seed => the test for the code with that change]`. What a change makes of a value is worked out once and not for
every input: a module of emitted IR is long. -/
def changedTest (copied : NameSet) (test : Expr) : MetaM Expr := do
  let env ← getEnv
  let full := mkNatLit fuel
  withLocalDeclD `asked (mkConst ``Nat) fun asked => do
    let values := test.getUsedConstants.filter fun name => copied.contains name && !(env.find? name).any (·.type.isForall)
    let rec held (rest : List Name) (test : Expr) : MetaM Expr := do
      let name :: rest := rest | return (← mkListLit (← mkArrow (mkConst ``Nat) (mkConst ``Bool)) [renamed copied asked full test])
      withLetDecl name (← getConstInfo name).type (renamed copied asked full (mkConst name)) fun one => do
        mkLetFVars #[one] (← held rest (test.replace fun part => if part.isConstOf name then some one else none))
    mkLambdaFVars #[asked] (← held values.toList test)

abbrev Test := Nat → List (Nat → Bool)

/-- Runs `work` with the compiled test. -/
unsafe def running {α : Type} (copied : NameSet) (test : Expr) (work : Test → MetaM α) : MetaM α := do
  let nat := mkConst ``Nat
  let kind ← mkArrow nat (← mkAppM ``List #[← mkArrow nat (mkConst ``Bool)])
  Breaks.within (τ := Test) kind [Breaks.guarded (← changedTest copied test)] true fun run => run.elim (throwError "the statement did not run") work

/-- The input that makes the statement false for the changed code and true for what ships. `first` are those that showed another one. -/
def shows (test : Test) (first : List Nat) (change : Nat) : BaseIO (Option Nat) := do
  let some real := (test 0).head? | return none
  let some changed := (test change).head? | return none
  let wrong := fun seed => !changed seed && real seed
  if let some seed := first.find? wrong then return some seed
  let start ← IO.monoMsNow
  for part in [0:tries / 100] do
    if part * 100 ≥ fewest && (← IO.monoMsNow) > start + patience then return none
    if let some seed := (List.range 100).find? fun one => wrong (part * 100 + one) then return some (part * 100 + seed)
  return none

/-- Lets Lean pick inputs out of what the code and the statement compare with, as Breaks.lean does. -/
def prepare (shipped : List Name) (statement : Expr) (reached : List Name) : MetaM Unit := do
  let env ← getEnv
  if env.contains `LlvmSubset.Module then
    let (_, _, found) ← (do reached.forM fun one => Breaks.writes shipped (mkConst one)
                            Breaks.writes shipped statement).run ({}, {})
    Breaks.sampleNumbers (found.numbers.reverse.eraseDups.take Breaks.ints.size)
  else reached.forM (Breaks.sampleSource · reached)

/-- "`name` answers what `name` answers, whatever it is given", with a name of its own for the one that ships, so that only the other is
changed. A function of emitted IR is run on words, when it takes nothing else. -/
def sameAnswer (name : Name) : MetaM (Option Expr) := do
  let env ← getEnv
  let info ← getConstInfo name
  let shipped := fun (one : Name) (info : ConstantInfo) => do
    addAndCompile (.defnDecl { name := `asShipped ++ one, levelParams := info.levelParams, type := info.type, value := .const one (info.levelParams.map mkLevelParam), hints := .abbrev, safety := .safe })
  if let some func := Breaks.functionOf env name then
    let home := name.getPrefix
    let some module ← pure ((env.find? (home ++ `module)).filter (·.type.isConstOf `LlvmSubset.Module)) | return none
    let some types := (((func.getString!).drop 2).toNat?).bind (Breaks.signature env home ·) | return none
    if types.any fun type => !type.startsWith "i" then return none
    shipped module.name module
    return ← withLocalDeclsD (types.toArray.zipIdx.map fun (type, i) => (Name.mkSimple s!"input{i}", fun _ => pure (mkConst (if type == "i1" then ``Bool else ``Int64)))) fun inputs => do
      let word := fun (type : String) (input : Expr) => mkAppM ``Int.bmod #[mkApp (mkConst ``Int64.toInt) input, mkNatLit (2 ^ ((type.drop 1).toNat?.getD 64))]
      let given ← (types.zip inputs.toList).mapM fun (type, input) => do
        mkAppM `LlvmSubset.Val.int #[← if type == "i1" then pure (mkApp (mkConst ``Bool.toInt) input) else word type input]
      let run := fun (one : Name) => do
        mkAppM `LlvmSubset.runFn #[mkConst one, mkNatLit 128, mkConst name, ← mkListLit (mkConst `LlvmSubset.Val) given, mkConst `LlvmSubset.St.empty]
      return some (← mkForallFVars inputs (← mkEq (← mkAppM `answersAlike #[← run (`asShipped ++ module.name), ← run module.name]) (mkConst ``Bool.true)))
  if info.type.isConstOf `LlvmSubset.Module then return none
  shipped name info
  let levels := info.levelParams.map mkLevelParam
  some <$> forallTelescope info.type fun xs _ => do
    mkForallFVars xs (← mkEq (mkAppN (.const (`asShipped ++ name) levels) xs) (mkAppN (.const name levels) xs))

unsafe def small (brief : Bool) (since : IO.Ref Nat) (shipped : List Name) (theorems : List Name) : MetaM Unit := do
  Breaks.sampleRuns
  let env ← getEnv
  let ours := fun name => (env.getModuleIdxFor? name).any (fun at_ => shipped.contains (Breaks.homeOf env at_)) &&
    (env.find? name).any (· matches .defnInfo _) && !env.isProjectionFn name && !isMatcherCore env name
  let mut about : List (Name × Expr × NameSet) := []
  for name in theorems do
    let type := (← getConstInfo name).type
    let direct := type.getUsedConstants.toList
    let named := reachedCode env shipped direct
    about := (name, type, named.filter fun one => ours one) :: about
  about := about.reverse
  let reached : NameSet := about.foldl (init := {}) fun all (_, _, some_) => some_.foldl (·.insert ·) all
  let mut changes : Array Change := #[]
  let mut data : NameMap Expr := {}
  for name in reached do
    let some info ← Breaks.body env name | continue
    if info.type.isConstOf ``Nat && env.contains `LlvmSubset.Module || info.type.isConstOf `LlvmSubset.Module then continue
    if isData info then
      let (value, _, made) ← (withLocalDeclD `asked (mkConst ``Nat) fun asked => do
        mkLambdaFVars #[asked] (← dataChanges asked info.value)).run (changes.size + 1, #[])
      data := data.insert name value
      changes := changes ++ made.map fun (at_, label) => { at_, home := name, label, value := none }
    else
      changes := (← changesOf info).foldl (init := changes) fun all (label, value) =>
        all.push { at_ := all.size + 1, home := name, label, value := some value }
  IO.eprintln s!"{changes.size} small changes in {reached.size} definitions"
  if changes.isEmpty then return
  let edited : NameSet := changes.foldl (init := {}) fun all change => all.insert change.home
  let overIr := env.contains `LlvmSubset.Module
  let show_ := fun (name : Name) => (privateToUserName name).toString (escape := false)
  let caught : IO.Ref (Std.HashMap Nat Name) ← IO.mkRef {}
  let lets : IO.Ref (List (Name × Change)) ← IO.mkRef []
  for (name, type, named) in about do
    let mine := changes.filter fun change => named.contains change.home
    let count ← if mine.isEmpty then pure none else withoutModifyingEnv do
      prepare shipped type (named.toList.filter fun one => !overIr || !(env.find? one).any (·.type.isConstOf `LlvmSubset.Module))
      let some (test, _) ← Breaks.computed #[] type | return none
      let copied ← between env (test.getUsedConstants.toList) edited
      -- It can still speak of the code: what the changes are in may run nowhere.
      if copied.isEmpty then return none
      compileCopies copied data changes
      running copied test fun test => do
        let mut first := []
        let mut count := 0
        for change in mine do
          if brief && (← caught.get).contains change.at_ then continue
          since.set (← IO.monoMsNow)
          match ← shows test first change.at_ with
          | some seed =>
            first := (seed :: first.erase seed).take 40
            count := count + 1
            caught.modify fun all => if all.contains change.at_ then all else all.insert change.at_ name
          | none => lets.modify ((name, change) :: ·)
        return some count
    match count with
    | some count => IO.println s!"SMALL\t{show_ name}\t{mine.size}\t{count}"
    | none =>
      for change in mine do lets.modify ((name, change) :: ·)
      IO.println s!"SMALL\t{show_ name}\t{mine.size}\t0"
  let known ← caught.get
  let missed := changes.filter fun change => !known.contains change.at_
  let told : IO.Ref (List (Nat × Name)) ← IO.mkRef []
  -- What a theorem names itself has to answer something else: a helper may differ where that never asks it.
  let asks := (about.flatMap fun (_, type, _) => type.getUsedConstants.toList.filter ours).eraseDups
  for name in asks do
    let within_ := reachedCode env shipped [name]
    let left := missed.filter fun change => within_.contains change.home
    if left.isEmpty then continue
    withoutModifyingEnv do
      let some claim ← sameAnswer name | return
      prepare shipped claim (within_.toList.filter ours)
      let some (test, _) ← Breaks.computed #[] claim | return
      let copied ← between env (test.getUsedConstants.toList) edited
      if copied.isEmpty then return
      compileCopies copied data changes
      running copied test fun test => do
        for change in left do
          since.set (← IO.monoMsNow)
          if (← shows test [] change.at_).isSome then told.modify ((change.at_, name) :: ·)
  let told ← told.get
  for change in missed do
    if told.any (·.1 == change.at_) then continue
    since.set (← IO.monoMsNow)
    let same ← change.value.elim (pure false) fun value => Breaks.answersTheSame shipped (mkConst change.home) value
    IO.println s!"ALIKE\t{show_ change.home}\t{change.label}\t{if same then "proved" else "no input tells"}"
  for (name, change) in (← lets.get).reverse do
    if let some by_ := (← caught.get)[change.at_]? then
      unless brief do IO.println s!"LETS\t{show_ name}\t{show_ change.home}\t{change.label}\t{show_ by_}"
    else if told.any fun (at_, named) => at_ == change.at_ && (about.find? (·.1 == name)).any (·.2.1.getUsedConstants.contains named) then IO.println s!"THROUGH\t{show_ name}\t{show_ change.home}\t{change.label}"

end MutantKit.Useless

unsafe def main (args : List String) : IO UInt32 := do
  let how :: proofs :: code :: wanted := args
    | IO.eprintln "usage: small full|brief <proof module> <code module>[;<code module>...] <theorem>..."; return 2
  initSearchPath (← findSysroot)
  enableInitializersExecution
  let since ← IO.mkRef (← IO.monoMsNow)
  discard <| IO.asTask (prio := .dedicated) (Breaks.watch since)
  try
    discard <| Breaks.beside proofs.toName do
      let env ← getEnv
      let names := env.header.moduleData[(env.getModuleIdx? proofs.toName).get!.toNat]!.constNames
      let theorems := names.toList.filter fun name => wanted.contains ((privateToUserName name).toString (escape := false))
      MutantKit.Useless.small (how == "brief") since (Breaks.definitions code) theorems
      return []
  catch e =>
    -- Lean would wait for the watch before it says anything.
    IO.eprintln s!"the small changes were not tried: {e}"
    IO.Process.exit 2
  (← IO.getStdout).flush
  -- Lean would wait here for a search in changed code that never ends.
  IO.Process.exit 0
