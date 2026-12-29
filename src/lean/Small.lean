import Edits
import Copies
/-!
# What the theorems of a file say of code with one small thing changed in it [PROVER-SMALL] [PROVER-FAMILY]

`lean --run Small.lean full <proof module> <code module>[;<code module>...] <theorem>...`, with the theorems that every other check
let pass. Useless code is wrong nearly everywhere. A theorem about a remainder notices that, and holds for a price that is two too
high. So every definition that these theorems reach is changed in one place at a time: an operator, a number, a condition, an input,
a step left out. Each statement is computed for each change. It is caught when an input makes a statement false that is true of the
shipped code.

* `SMALL<TAB>theorem<TAB>made<TAB>caught`: the changes in the code that this theorem reaches, and those that it notices by itself;
* `LETS<TAB>theorem<TAB>definition<TAB>change<TAB>who`: one that it holds for, and the theorem that catches it;
* `THROUGH<TAB>theorem<TAB>definition<TAB>change`: nobody catches it, and an input shows that the code answers something else;
* `ALIKE<TAB>theorem<TAB>definition<TAB>change`: nobody catches it, and Lean's kernel accepts a proof that what this theorem runs is the same code;
* `UNDECIDED<TAB>theorem<TAB>definition<TAB>change`: nobody catches it, no input that was tried tells it from the shipped code, and nothing
  proves that it is the same: `500 -> 900` for one order number in ten thousand million looks just so.

Each change that a theorem does not notice has one of these four lines for it.

`full:2/4` tries the third share of four: each change goes to one share, and the counts of the shares add up.
-/
open Lean Meta

namespace MutantKit.Useless

/-- How many inputs each change gets at least, how many at most, and the milliseconds past which it gets no more than it has to. -/
def fewest : Nat := 100
def tries : Nat := 4000
def patience : Nat := 100

/-- How many milliseconds all rounds together get. Past it the program ends, and what it was asked about is undecided. -/
def whole : Nat := 420000

/-- The expression with nothing left of its proofs but what they show. A proof about the shipped code need not fit the changed one, and
no proof runs. -/
def withoutProofs (e : Expr) : MetaM Expr :=
  Meta.transform e (pre := fun part => do
    if part.isLit || part.isBVar || part.isFVar || part.isSort then return .done part
    if ← isProof part then return .done (mkApp (mkConst ``lcProof) (← inferType part)) else return .continue)

/-- How many changes one round compiles and tries: Lean takes minutes to compile thousands of them at once. -/
def round : Nat := 500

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

/-- Whether an instruction of emitted IR answers the same whichever of its last two operands comes first, by the name of its operation. -/
def eitherWayInIr (made : Name) (args : Array Expr) : Bool :=
  (`LlvmSubset.Instr).isPrefixOf made && (made :: args.toList.filterMap (·.constName?)).any fun
    | .str _ last => ["add", "mul", "and", "or", "xor", "orDisjoint", "eq", "ne"].contains last
    | _ => false

/-- Data with every small change of it inside, each behind its number: a number one higher or lower, another word of the same kind, two
neighbours that change places, an entry of a list left out. Only those that are `mine` are written out: the others are counted. A module of emitted IR is too long to be written out once for each. -/
partial def dataChanges (mine : Nat → Bool) (asked e : Expr) : StateRefT (Nat × Array (Nat × String)) MetaM Expr := do
  let type ← inferType e
  let number := (← getNatValue? e).map Int.ofNat <|> (← getIntValue? e)
  if let some n := number then
    let isNat := type.isConstOf ``Nat
    let others := [n + 1, n - 1].filter fun one => !isNat || one ≥ 0
    return ← others.foldlM (init := e) fun kept one => do
      choice type kept (pure s!"{n} -> {one}") (if isNat then mkNatLit one.toNat else toExpr one)
  let head := e.getAppFn
  let some name := head.constName? | return e
  let some (.ctorInfo made) := (← getEnv).find? name | return e
  let args := e.getAppArgs
  if args.isEmpty then
    let words := (← getConstInfoInduct made.induct).ctors
    let plain ← words.filterM fun one => return one != name && !(← getConstInfo one).type.isForall
    return ← (if plain.length > 16 then plain.take 2 else plain).foldlM (init := e) fun kept one =>
      choice type kept (pure s!"{name.getString!} -> {one.getString!}") (mkConst one head.constLevels!)
  -- Written out only for a change that is made: thousands are only counted.
  let shown : MetaM String := return (toString (← ppExpr e)).replace "\n" " " |>.take 80
  let mut new := args
  for i in [made.numParams:args.size] do new := new.set! i (← dataChanges mine asked args[i]!)
  let mut out := mkAppN head new
  if name == ``List.cons then return ← choice type out (return s!"without {← shown}") args[2]!
  for i in [made.numParams:args.size - 1] do
    if args[i]! != args[i + 1]! && !(i + 2 == args.size && eitherWayInIr name args) && (← inferType args[i]!) == (← inferType args[i + 1]!) then
      out ← choice type out (return s!"{← shown} with inputs {i + 1} and {i + 2} swapped") (mkAppN head ((args.set! i args[i + 1]!).set! (i + 1) args[i]!))
  return out
where
  choice (type kept : Expr) (label : MetaM String) (changed : Expr) : StateRefT (Nat × Array (Nat × String)) MetaM Expr := do
    let (at_, _) ← get
    unless mine at_ do modify (fun (_, all) => (at_ + 1, all)); return kept
    let label ← label
    modify fun (_, all) => (at_ + 1, all.push (at_, label.replace "\t" " "))
    return picked asked at_ type changed kept

abbrev Test := Nat → Nat → List (Nat → Bool)

/-- Runs `work` with the compiled test. -/
unsafe def running {α : Type} (copied : NameSet) (test : Expr) (work : Test → MetaM α) : MetaM α := do
  let nat := mkConst ``Nat
  let kind ← mkArrow nat (← mkArrow nat (← mkAppM ``List #[← mkArrow nat (mkConst ``Bool)]))
  Breaks.within (τ := Test) kind [Breaks.guarded (← changedTest copied test)] true fun run => run.elim (throwError "the statement did not run") work

/-- What a test says of an input, and whether the copies went as deep as they may. -/
def said (mark : IO.Ref Bool) (test : Nat → Bool) (seed : Nat) : IO (Bool × Bool) := do
  mark.set false
  let holds ← IO.lazyPure fun _ => test seed
  return (holds, ← mark.get)

/-- The input that makes the statement false for the changed code and true for what ships. `first` are those that showed another one. A
change that runs on for ever where the code ends does not do what the statement says. -/
def shows (mark : IO.Ref Bool) (test : Test) (first : List Nat) (change : Nat) : IO (Option Nat) := do
  let some real := (test 0 fuel).head? | return none
  let some changed := (test change fuel).head? | return none
  let some further := (test change deep).head? | return none
  let wrong := fun seed => do
    let (holds, deepest) ← said mark changed seed
    if holds && !deepest then return false
    let (right, long) ← said mark real seed
    if !right || long then return !holds && right
    if !holds then return true
    return (← said mark further seed).2
  if let some seed ← first.findM? wrong then return some seed
  let start ← IO.monoMsNow
  for part in [0:tries / 100] do
    if part * 100 ≥ fewest && (← IO.monoMsNow) > start + patience then return none
    if let some seed ← (List.range 100).findM? fun one => wrong (part * 100 + one) then return some (part * 100 + seed)
  return none

/-- `shows`, and on standard error each change that takes seconds: such a one is behind a check that runs out of time. -/
def showsIn (what : String) (mark : IO.Ref Bool) (test : Test) (first : List Nat) (change : Change) : IO (Option Nat) := do
  let start ← IO.monoMsNow
  let seed ← shows mark test first change.at_
  let took := (← IO.monoMsNow) - start
  if took > 2000 then IO.eprintln s!"slow\t{what}\t{change.home}, {change.label}\t{took} ms"
  return seed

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
  let levels := info.levelParams.map mkLevelParam
  -- Its callers may never give it the smallest number and -1, and this does: so what ships is compiled again with the division that survives it.
  let ships :: _ ← Breaks.compiledAgain [.const name levels] | return none
  some <$> forallTelescope info.type fun xs _ => do
    mkForallFVars xs (← mkEq (mkAppN ships xs) (mkAppN (.const name levels) xs))

/-- What `name` runs, with everything between it and the change written out. Nothing when a recursion is in between. -/
partial def writtenOut (between_ : NameSet) (change : Change) (name : Name) (within_ : List Name := []) : MetaM (Option Expr) := do
  if name == change.home then return change.value
  if within_.contains name then return none
  let some (.defnInfo info) := (← getEnv).find? name | return none
  let mut value := info.value
  for one in value.getUsedConstants do
    if !between_.contains one then continue
    let some inner ← writtenOut between_ change one (name :: within_) | return none
    if !(← getConstInfo one).levelParams.isEmpty then return none
    value := value.replace fun part => if part.isConstOf one then some inner else none
  Core.betaReduce value

/-- The shipped definitions that a statement runs, itself or through definitions of the proof files. -/
partial def askedFor (env : Environment) (ours : Name → Bool) (open_ : List Name) (seen : NameSet := {}) (found : List Name := []) : List Name :=
  match open_ with
  | [] => found
  | name :: rest =>
    if seen.contains name || !Breaks.ownModule env name then askedFor env ours rest seen found
    else if ours name then askedFor env ours rest (seen.insert name) (name :: found)
    else askedFor env ours (((env.find? name).bind (·.value?)).elim [] (·.getUsedConstants.toList) ++ rest) (seen.insert name) found

/-- Whether the changed code is proved to be what ships: the definition itself, or else each function that the theorems run, with the
change written out in it. A helper may differ where they never ask it. -/
def provedSame (shipped : List Name) (hints asks : List Name) (change : Change) : MetaM Bool := do
  let some value := change.value | return false
  if ← Breaks.answersTheSame shipped (mkConst change.home) value hints then return true
  if asks.isEmpty || asks.contains change.home then return false
  asks.allM fun name => do
    let between_ ← between (← getEnv) [name] ((∅ : NameSet).insert change.home)
    let some whole ← writtenOut between_ change name | return false
    Breaks.answersTheSame shipped (mkConst name) whole hints

/-- The changes that are `mine` in these definitions, those of data of the machine as one definition that holds them all, and how many
changes there are in all. -/
def gathered (reached : NameSet) (mine : Nat → Bool) : MetaM (Array Change × NameMap Expr × Nat) := do
  let env ← getEnv
  let mut changes : Array Change := #[]
  let mut data : NameMap Expr := {}
  let mut next := 1
  for name in reached do
    let some info ← Breaks.body env name | continue
    if info.type.isConstOf ``Nat && env.contains `LlvmSubset.Module || info.type.isConstOf `LlvmSubset.Module then continue
    if isData info then
      let (value, after, made) ← (withLocalDeclD `asked (mkConst ``Nat) fun asked => do
        mkLambdaFVars #[asked] (← dataChanges mine asked info.value)).run (next, #[])
      if !made.isEmpty then data := data.insert name value
      changes := changes ++ made.map fun (at_, label) => { at_, home := name, label, value := none }
      next := after
    else
      for (label, value) in ← changesOf info do
        if mine next then changes := changes.push { at_ := next, home := name, label, value := some value }
        next := next + 1
  return (changes, data, next - 1)

/-- What the theorems say of one round of changes. -/
unsafe def tried (since : IO.Ref Nat) (mark : IO.Ref Bool) (shipped hints : List Name) (ours : Name → Bool)
    (about : List (Name × Expr × NameSet)) (changes : Array Change) (data : NameMap Expr) : MetaM Unit := do
  let env ← getEnv
  let edited : NameSet := changes.foldl (init := {}) fun all change => all.insert change.home
  let overIr := env.contains `LlvmSubset.Module
  let show_ := fun (name : Name) => (privateToUserName name).toString (escape := false)
  let caught : IO.Ref (Std.HashMap Nat Name) ← IO.mkRef {}
  let lets : IO.Ref (List (Name × Change)) ← IO.mkRef []
  for (name, type, named) in about do
    let mine := changes.filter fun change => named.contains change.home
    let start ← IO.monoMsNow
    let count ← if mine.isEmpty then pure none else withoutModifyingEnv do
      prepare shipped type (named.toList.filter fun one => !overIr || !(env.find? one).any (·.type.isConstOf `LlvmSubset.Module))
      let some (test, _) ← Breaks.computed #[] type | return none
      let copied ← between env (test.getUsedConstants.toList) edited (dividing := true)
      -- It can still speak of the code: what the changes are in may run nowhere.
      if copied.isEmpty then return none
      since.set (← IO.monoMsNow)
      compileCopies copied data changes
      running copied test fun test => do
        let mut first := []
        let mut count := 0
        for change in mine do
          since.set (← IO.monoMsNow)
          match ← showsIn (show_ name) mark test first change with
          | some seed =>
            first := (seed :: first.erase seed).take 40
            count := count + 1
            caught.modify fun all => if all.contains change.at_ then all else all.insert change.at_ name
          | none => lets.modify ((name, change) :: ·)
        return some count
    IO.eprintln s!"small\t{show_ name}\t{mine.size}\t{(← IO.monoMsNow) - start} ms"
    match count with
    | some count => IO.println s!"SMALL\t{show_ name}\t{mine.size}\t{count}"
    | none =>
      for change in mine do lets.modify ((name, change) :: ·)
      IO.println s!"SMALL\t{show_ name}\t{mine.size}\t0"
  let known ← caught.get
  let missed := changes.filter fun change => !known.contains change.at_
  let told : IO.Ref (List (Nat × Name)) ← IO.mkRef []
  -- What a theorem runs, itself or through definitions of the proof file, has to answer something else: a helper may differ where that never asks it.
  let asked : NameMap (List Name) := about.foldl (init := {}) fun all (name, type, _) => all.insert name (askedFor env ours type.getUsedConstants.toList)
  let asks := (about.flatMap fun (name, _, _) => asked.getD name []).eraseDups
  for name in asks do
    let within_ := reachedCode env shipped [name]
    let left := missed.filter fun change => within_.contains change.home
    if left.isEmpty then continue
    withoutModifyingEnv do
      let some claim ← sameAnswer name | return
      prepare shipped claim (within_.toList.filter ours)
      let some (test, _) ← Breaks.computed #[] claim | return
      let copied ← between env (test.getUsedConstants.toList) edited (dividing := true)
      if copied.isEmpty then return
      since.set (← IO.monoMsNow)
      compileCopies copied data changes
      running copied test fun test => do
        for change in left do
          since.set (← IO.monoMsNow)
          if (← showsIn (show_ name) mark test [] change).isSome then told.modify ((change.at_, name) :: ·)
  IO.eprintln s!"{missed.size} of {changes.size} changes caught by nobody"
  let told ← told.get
  -- Which changes are the same code for a theorem that runs these functions. One that another theorem's function shows to be wrong is asked too.
  let same : IO.Ref (Std.HashMap (Nat × List Name) Bool) ← IO.mkRef {}
  for (name, change) in (← lets.get).reverse do
    let one := s!"{show_ name}\t{show_ change.home}\t{change.label}"
    if let some by_ := known[change.at_]? then IO.println s!"LETS\t{one}\t{show_ by_}"; continue
    let runs := (asked.getD name []).filter fun one => (reachedCode env shipped [one]).contains change.home
    if told.any fun (at_, shown) => at_ == change.at_ && runs.contains shown then IO.println s!"THROUGH\t{one}"; continue
    let alike ← match (← same.get)[(change.at_, runs)]? with
      | some alike => pure alike
      | none => do
        since.set (← IO.monoMsNow)
        let alike ← provedSame shipped hints runs change
        same.modify (·.insert (change.at_, runs) alike)
        pure alike
    IO.println s!"{if alike then "ALIKE" else "UNDECIDED"}\t{one}"

/-- Every change of this share, in rounds. -/
unsafe def small (share shares : Nat) (since : IO.Ref Nat) (shipped : List Name) (theorems hints : List Name) : MetaM Unit := do
  Breaks.sampleRuns
  -- The one that the copies set: Lean's interpreter keeps its own, apart from this program's.
  let mark ← evalExpr (IO.Ref Bool) (← inferType (mkConst ``Breaks.wentDeepest)) (mkConst ``Breaks.wentDeepest) (safety := .unsafe)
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
  let all := (← gathered reached fun _ => false).2.2
  if share == 0 then IO.eprintln s!"{all} small changes in {reached.size} definitions"
  let rounds := (all / shares + round) / round
  for one in [0:rounds] do
    since.set (← IO.monoMsNow)
    let (changes, data, _) ← gathered reached fun at_ => at_ % (shares * rounds) == share + shares * one
    unless changes.isEmpty do tried since mark shipped hints ours about changes data
    (← IO.getStdout).flush

end MutantKit.Useless

unsafe def main (args : List String) : IO UInt32 := do
  let how :: proofs :: code :: wanted := args
    | IO.eprintln "usage: small full[:<share>/<shares>] <proof module> <code module>[;<code module>...] <theorem>..."; return 2
  let (how, share, shares) : String × Nat × Nat := match how.splitOn ":" with
    | [how] => (how, 0, 1)
    | [how, part] => match (part.splitOn "/").map String.toNat? with
      | [some share, some shares] => (how, share, shares)
      | _ => (how, 0, 0)
    | _ => (how, 0, 0)
  if how != "full" || share ≥ shares then IO.eprintln "small: the share is not one of the shares"; return 2
  initSearchPath (← findSysroot)
  enableInitializersExecution
  let since ← IO.mkRef (← IO.monoMsNow)
  discard <| IO.asTask (prio := .dedicated) (Breaks.watch since)
  discard <| IO.asTask (α := Unit) (prio := .dedicated) do
    IO.sleep MutantKit.Useless.whole.toUInt32
    IO.eprintln "the time for all small changes was up"
    IO.Process.exit 3
  try
    discard <| Breaks.beside proofs.toName do
      let env ← getEnv
      let names := env.header.moduleData[(env.getModuleIdx? proofs.toName).get!.toNat]!.constNames
      let theorems := names.toList.filter fun name => wanted.contains ((privateToUserName name).toString (escape := false))
      -- A theorem of the proof file about its code may show that two ways of writing it are one. The kernel checks what comes of it.
      let hints ← names.toList.filterM fun name => do
        if !(env.find? name).any (·.type.getForallBody.isEq) || name.isInternalDetail then return false
        return (← collectAxioms name).all [``propext, ``Classical.choice, ``Quot.sound].contains
      MutantKit.Useless.small share shares since (Breaks.definitions code) theorems hints
      return []
  catch e =>
    -- Lean would wait for the watch before it says anything.
    IO.eprintln s!"the small changes were not tried: {e}"
    IO.Process.exit 2
  (← IO.getStdout).flush
  -- Lean would wait here for a search in changed code that never ends.
  IO.Process.exit 0
