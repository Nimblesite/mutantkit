import Useless
/-!
# The code and all that stands between it and a statement, compiled again with changes in it

A proof file can speak of the code through definitions of its own, also through one that calls itself. So everything on the way from a
statement to the changed definitions gets a copy that takes the number of a change.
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
  /-- For a compiled function that gets another input than its caller gave: the function by its name, which input, at which number, and
  whether a run showed that this answers something else, and the numbers that show it: a limit is told from another one by a number between them. -/
  moved : Option (Name × Nat × Int × Bool × List Int) := none

/-- How deep a changed copy may call itself before what ships answers for it: a change can make a recursion endless. One that goes on past
`deep` where the code itself stays within `fuel` is taken for endless. -/
def fuel : Nat := 40
def deep : Nat := 2000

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

/-- The copy of a definition that takes the number of a change and how deep it may still go. -/
def copyOf (name : Name) : Name := `changed ++ name

/-- `e` with each definition of `copied` replaced by its copy. -/
def renamed (copied : NameSet) (asked left e : Expr) : Expr :=
  e.replace fun
    | .const name levels =>
      let name := (Compiler.isUnsafeRecName? name).getD name
      if copied.contains name then some (mkApp2 (.const (copyOf name) levels) asked left) else none
    | _ => none

/-- Every definition of the proof files and the code between `names` and the `changed` definitions, those included. With `dividing` also the
way to each one that divides signed words: a change can take away the check in front of a division, and only a copy divides safely. -/
partial def between (env : Environment) (names : List Name) (changed : NameSet) (dividing : Bool := false) : MetaM NameSet := do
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
  if dividing && !open_.isEmpty then
    open_ := open_ ++ (uses.toList.filter fun (_, used) => used.any fun one => Breaks.guards.any (·.1 == one)).map (·.1)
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
      mkLambdaFVars xs (mkApp4 (mkConst ``cond [level]) answers (mkApp (mkConst ``Breaks.deepest) left) (mkAppN (.const name levels) xs) changed)
    copies := made (copyOf name) type value :: copies
  let names := copies.map (·.name)
  withOptions (debug.skipKernelTC.set · true) do addAndCompile (.mutualDefnDecl (copies.map fun one => { one with all := names, value := Breaks.guarded one.value }))

/-- `fun change left => [fun seed => the test for the code with that change, which may go that deep]`. What a change makes of a value is worked out once and not for
every input: a module of emitted IR is long. -/
def changedTest (copied : NameSet) (test : Expr) : MetaM Expr := do
  let env ← getEnv
  withLocalDeclD `asked (mkConst ``Nat) fun asked => withLocalDeclD `full (mkConst ``Nat) fun full => do
    let values := test.getUsedConstants.filter fun name => copied.contains name && !(env.find? name).any (·.type.isForall)
    let rec held (rest : List Name) (test : Expr) : MetaM Expr := do
      let name :: rest := rest | return (← mkListLit (← mkArrow (mkConst ``Nat) (mkConst ``Bool)) [renamed copied asked full test])
      withLetDecl name (← getConstInfo name).type (renamed copied asked full (mkConst name)) fun one => do
        mkLetFVars #[one] (← held rest (test.replace fun part => if part.isConstOf name then some one else none))
    mkLambdaFVars #[asked, full] (← held values.toList test)

end MutantKit.Useless
