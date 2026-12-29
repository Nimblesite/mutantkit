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
* `OUTSIDE<TAB>theorem<TAB>definition<TAB>change`: a moved input that an assumption about that input alone rules out;
* `UNDECIDED<TAB>theorem<TAB>definition<TAB>change`: nobody catches it, no input that was tried tells it from the shipped code, and nothing
  proves that it is the same: `500 -> 900` for one order number in ten thousand million looks just so.

Each change that a theorem does not notice has one of these five lines for it.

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
  -- A list of more than a few instructions is written as several, put together.
  if name == ``List.append && e.getAppNumArgs == 3 then
    return mkApp2 (mkApp head e.getAppArgs[0]!) (← dataChanges mine asked e.appFn!.appArg!) (← dataChanges mine asked e.appArg!)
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
def prepare (shipped : List Name) (statement : Expr) (reached : List Name) (moved : List Int := []) : MetaM Unit := do
  let env ← getEnv
  if env.contains `LlvmSubset.Module then
    let (_, _, found) ← (do reached.forM fun one => Breaks.writes shipped (mkConst one)
                            Breaks.writes shipped statement).run ({}, {})
    Breaks.sampleNumbers (moved ++ found.numbers.reverse.eraseDups.take Breaks.ints.size)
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

/-- One way to move an input of a compiled function: `func`, its input `place` of that many `bits`, and at `point` the answer for `from_`,
or a crash. -/
structure Move where
  func : Name
  home : Name
  place : Nat
  bits : Nat
  point : Int
  from_ : Option Int
  shown : Bool

/-- [PROVER-HOLES] What moves the inputs of the compiled functions that the theorems run. A claim that a number is between 3 and 9, or that
speaks of odd inputs only, holds for code that is wrong at a point nobody wrote down. The points come from `seed`, so nobody can write a
theorem around them. The answers come from the numbers in the code and from the other points: a move that is shown to change nothing is none. -/
unsafe def movesOf (since : IO.Ref Nat) (shipped asks : List Name) (seed : Nat) : MetaM (List Move) := do
  let env ← getEnv
  if !env.contains `LlvmSubset.Module then return []
  asks.flatMapM fun func => do
    let some home := Breaks.functionOf env func | return []
    let said := (((home.getString!).drop 2).toNat?).bind (Breaks.signature env home.getPrefix ·)
    -- Where the module does not say what a function takes, each input is a word, and nothing shows what a move of it changes.
    let types ← match said with | some types => pure types | none => pure (List.replicate (← inputsOf home) "i64")
    let (_, _, found) ← (Breaks.writes shipped (mkConst home)).run ({}, {})
    let module := mkConst (home.getPrefix ++ `module)
    let ints ← mkAppM ``List #[mkConst ``Int]
    let run := fun (given : Expr) => do
      let given ← mkAppM ``List.map #[← withLocalDeclD `one (mkConst ``Int) fun one => do mkLambdaFVars #[one] (← mkAppM `LlvmSubset.Val.int #[one]), given]
      mkAppM `LlvmSubset.runFn #[module, mkNatLit 128, mkConst func, given, mkConst `LlvmSubset.St.empty]
    -- Compiled, because Lean's kernel takes minutes for a loop.
    since.set (← IO.monoMsNow)
    let alike ← evalExpr (List (List Int → List Int → Bool)) (← mkAppM ``List #[← mkArrow ints (← mkArrow ints (mkConst ``Bool))])
      (← withLocalDeclsD #[(`one, fun _ => pure ints), (`other, fun _ => pure ints)] fun both => do
        mkListLit (← mkArrow ints (← mkArrow ints (mkConst ``Bool))) [← mkLambdaFVars both (← mkAppM `answersAlike #[← run both[0]!, ← run both[1]!])]) (safety := .unsafe)
    types.zipIdx.flatMapM fun (type, place) => do
      let some bits := if type.startsWith "i" then (type.drop 1).toNat? else none | return []
      let top : Int := 2 ^ (bits - 1)
      let some_ := fun (i : Nat) (least greatest : Int) => least + Int.ofNat (Breaks.mixed seed (16 * place + i) % (greatest - least + 1).toNat)
      let points := if bits == 1 then [0, 1] else if bits < 16 then [some_ 1 1 (top - 1), some_ 2 (-top) (-1)]
        else [some_ 1 10 99, some_ 2 1000 (top / 4), some_ 3 (-top / 2) (-1000)]
      let froms := (points ++ (found.numbers.reverse.flatMap fun n => [n, n + 1]) ++ [0, 1]).eraseDups.filter fun n => bits == 1 && (n == 0 || n == 1) || bits > 1 && -top ≤ n && n < top
      points.flatMapM fun point => do
        let crash : Move := { func, home, place, bits, point, from_ := none, shown := true }
        let mut out := [crash]
        for from_ in froms do
          if from_ == point || out.length > 4 then continue
          -- A function that also takes an address cannot be run here on its own: whether the move changes something stays open.
          if said.isNone || types.any fun type => !type.startsWith "i" then out := { crash with from_ := some from_, shown := false } :: out; continue
          let tells ← [0, 1, 2, 3].anyM fun way => do
            let others := types.zipIdx.map fun (type, i) => if type == "i1" then Int.ofNat (way / (i % 2 + 1) % 2) else [0, 1, 7, 100][(way + i) % 4]!
            since.set (← IO.monoMsNow)
            return alike.any fun alike => !alike (others.set place point) (others.set place from_)
          if tells then out := { crash with from_ := some from_ } :: out
        return out
where
  inputsOf (home : Name) : MetaM Nat := do
    let part := fun (field : Name) (one : Expr) => do whnf (← mkAppM field #[one])
    let some (_, entry, _) := (← part `LlvmSubset.Func.blocks (mkConst home)).app3? ``List.cons | return 0
    let mut left ← part `LlvmSubset.Block.params entry
    let mut count := 0
    repeat
      let some (_, _, rest) := left.app3? ``List.cons | break
      left ← whnf rest
      count := count + 1
    return count

/-- Whether every run of the compiled function `func` that the statement speaks of, but for those on a number written down, gets a variable
in that place, of which an assumption alone says that it is not `point`. -/
def ruledOut (ours : Name → Bool) (statement : Expr) (func : Name) (place : Nat) (point : Int) : MetaM Bool := do
  let env ← getEnv
  let written ← deltaExpand statement fun name => Breaks.ownModule env name && !ours name && !(`LlvmSubset).isPrefixOf name &&
    (env.getModuleIdxFor? name).any fun at_ => !(`LlvmSubset).isPrefixOf (Breaks.homeOf env at_)
  forallTelescope (← Core.betaReduce written) fun xs rest => do
    let assumed ← xs.toList.filterMapM fun x => do let type ← inferType x; return if ← isProp type then some type else none
    let excluded := fun (one : Expr) => assumed.anyM fun part => do
      if !part.containsFVar one.fvarId! || part.hasAnyFVar (· != one.fvarId!) || !(← inferType one).isConstOf ``Int then return false
      let some test ← observing? (mkDecide (part.replaceFVar one (toExpr point))) | return false
      return ((Kernel.whnf env {} test).toOption).any (·.isConstOf ``Bool.false)
    let runs ← IO.mkRef (#[] : Array Expr)
    Meta.forEachExpr' rest fun part => do
      if part.isApp && part.getAppArgs.contains (mkConst func) then
        if let some list ← part.getAppArgs.findM? (fun one => return (← whnfR (← inferType one)).isAppOfArity ``List 1) then
          runs.modify (·.push list); return false
      return true
    let mut some_ := false
    for list in ← runs.get do
      let mut left ← whnf list
      for _ in [0:place] do
        let some (_, _, more) := left.app3? ``List.cons | return false
        left ← whnf more
      let some (_, one, _) := left.app3? ``List.cons | return false
      let some number := (← whnf one).app1? `LlvmSubset.Val.int | return false
      if !number.hasFVar then continue
      if !number.isFVar || !(← excluded number) then return false
      some_ := true
    return some_

/-- The changes that are `mine` in these definitions, those of data of the machine as one definition that holds them all, and how many
changes there are in all. -/
def gathered (reached : NameSet) (moves : List Move) (mine : Nat → Bool) : MetaM (Array Change × NameMap Expr × Nat) := do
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
      changes := changes ++ made.map fun (at_, label) => { at_, home := name, label, value := none }
      next := after
      let mut asked := []
      for move in moves.filter (·.home == name) do
        if mine next then
          let says := match move.from_ with | some from_ => s!"it answers what it answers for {from_}" | none => "it crashes"
          changes := changes.push { at_ := next, home := name, label := s!"where input {move.place + 1} is {move.point}, {says}", value := none, moved := some (move.func, move.place, move.point, move.shown, move.point :: (move.from_.map fun from_ => (from_ + move.point) / 2).toList) }
          asked := (next, move.place, move.bits, move.point, move.from_) :: asked
        next := next + 1
      if !made.isEmpty || !asked.isEmpty then
        data := data.insert name (← if asked.isEmpty then pure value else withLocalDeclD `asked (mkConst ``Nat) fun one => do
          mkLambdaFVars #[one] (← mkAppM `movedInput #[one, toExpr asked, value.beta #[one]]))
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
    -- An inner function never gets most numbers, so its inputs are moved only for a theorem that runs it itself.
    let runs := askedFor env ours type.getUsedConstants.toList
    let mine := changes.filter fun change => named.contains change.home && change.moved.all (runs.contains ·.1)
    let start ← IO.monoMsNow
    let count ← if mine.isEmpty then pure none else withoutModifyingEnv do
      prepare shipped type (named.toList.filter fun one => !overIr || !(env.find? one).any (·.type.isConstOf `LlvmSubset.Module)) (mine.toList.flatMap fun change => (change.moved.map (·.2.2.2.2)).getD []).eraseDups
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
    let left := missed.filter fun change => within_.contains change.home && change.moved.isNone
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
    if let some (func, place, point, shown, _) := change.moved then
      let some (_, type, _) := about.find? (·.1 == name) | continue
      IO.println s!"{if ← ruledOut ours type func place point then "OUTSIDE" else if shown then "THROUGH" else "UNDECIDED"}\t{one}"
      continue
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
  let asks := (about.flatMap fun (_, type, _) => askedFor env ours type.getUsedConstants.toList).eraseDups
  let moves ← movesOf since shipped asks ((hash (toString (about.map (·.2.1)))).toNat)
  let all := (← gathered reached moves fun _ => false).2.2
  if share == 0 then IO.eprintln s!"{all} small changes in {reached.size} definitions"
  let rounds := (all / shares + round) / round
  for one in [0:rounds] do
    since.set (← IO.monoMsNow)
    let (changes, data, _) ← gathered reached moves fun at_ => at_ % (shares * rounds) == share + shares * one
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
