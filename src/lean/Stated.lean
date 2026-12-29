/- [PROVER-SOURCE] Refuses a compiled module that isn't its source's. Code that runs while Lean compiles a file could write a
module of another file and stop Lean, and that module would pass every check of its proofs. So this process, in which no proof is
run, works out from the source what it defines and states, and compares that with the module.

`lean --run Stated.lean [--clean FILE] SOURCE MODULE COMPILED [JUDGED...]`, with the compiled imports on LEAN_PATH. JUDGED are the modules whose own
source is judged by itself: with any of them named, a module that stands on one that is neither judged nor Lean's own is refused. -/
import Lean
open Lean Elab Parser Meta

namespace ProofGuard.Stated

/-- `sorry` in place of `stx`. -/
def leftOut (stx : Syntax) : Syntax :=
  mkNode ``Term.sorry #[mkAtomFrom stx "sorry"]

/-- Whether a setting stands in `stx`: Lean runs a setting to learn its value, and no other part of a tactic of these files. -/
partial def hasSetting (stx : Syntax) : Bool :=
  stx.getKind == ``Tactic.valConfigItem || stx.getKind == ``Tactic.config || stx.getArgs.any hasSetting

/-- `stx` without its proofs: a theorem keeps its statement, a definition loses tactics with settings,
and a library `elab` registers its syntax without compiling its body. -/
partial def unproved (stx : Syntax) : Syntax :=
  match stx with
  | .node info kind parts =>
    if kind == ``Command.theorem then
      let body := mkNode ``Command.declValSimple
        #[mkAtomFrom stx ":=", leftOut stx, mkNode ``Termination.suffix #[mkNullNode, mkNullNode], mkNullNode]
      .node info kind ((parts.set! 2 (unproved parts[2]!)).set! 3 body)
    else if kind == ``Command.elabTail && parts.size ≥ 5 then
      .node info kind (parts.set! 4 (leftOut stx))
    else if kind == ``Term.byTactic && hasSetting stx then leftOut stx
    else .node info kind (parts.map unproved)
  | _ => stx

/-- Count every `Command.elab` inside `stx` (including those wrapped in `open … in elab`). -/
partial def countElabs (stx : Syntax) : Nat :=
  (if stx.getKind == ``Command.elab then 1 else 0) + stx.getArgs.foldl (init := 0) fun n a => n + countElabs a

/-- The commands that define and state nothing. -/
def silent : List Name := [``Command.check, ``Command.printAxioms, ``Command.moduleDoc]

def says (stx : Syntax) : Bool :=
  !silent.contains stx.getKind && !(stx.getKind == ``Command.declaration && stx[1].getKind == ``Command.example)

/-- What `file` defines and states, with no proof run. A tactic that the file writes is read and then forgotten, so that no code of a proof
file ever runs here, in a definition either: a definition that needs one has an error. -/
partial def stated (file : String) (name : Name) : IO (Environment × Nat) := do
  let input := mkInputContext (← IO.FS.readFile file) file
  let (header, start, messages) ← parseHeader input
  let (env, messages) ← processHeader header {} messages input
  if messages.hasErrors then throw <| IO.userError "Lean can't read its imports"
  let rec next (state : ModuleParserState) (command : Command.State) (tactics : Nat := 0) : IO (Environment × Nat) := do
    let scope := command.scopes.head!
    let (stx, state, messages) := parseCommand input
      { env := command.env, options := scope.opts, currNamespace := scope.currNamespace, openDecls := scope.openDecls } state {}
    if messages.hasErrors then throw <| IO.userError "Lean can't parse it"
    if isTerminalCommand stx then return (command.env, tactics)
    unless says stx do return ← next state command tactics
    let context := { fileName := file, fileMap := input.fileMap, snap? := none, cancelTk? := none }
    let (_, command) ← (Command.elabCommandTopLevel (unproved stx) context |>.run command).toIO fun _ => IO.userError "Lean stopped"
    if let some wrong := command.messages.toList.find? (·.severity matches .error) then
      throw <| IO.userError s!"without its proofs and its own tactics it has an error: {← wrong.toString}"
    next state { command with env := Tactic.tacticElabAttribute.ext.ext.setState command.env (Tactic.tacticElabAttribute.ext.ext.getState env) }
      (tactics + countElabs stx)
  next start (Command.mkState (env.setMainModule name))

/-- The module's constants, and the pairs of names that were found to stand for one thing. -/
structure Module where
  has : Std.HashMap Name ConstantInfo
  alike : IO.Ref (Std.HashSet (Name × Name))

/-- Whether `is` is `wanted`. Two proofs of one statement count as the same: the source was read without running any. The functions
that Lean makes for `match` have numbers in their names, and a proof that wasn't run took none: so these are compared, not named. -/
partial def same (it : Module) (wanted is : Expr) : MetaM Bool := do
  if wanted == is then return true
  if ← parts wanted is then return true
  try isProof wanted catch _ => return false
where
  parts : Expr → Expr → MetaM Bool
    | .mdata _ a, b | a, .mdata _ b => same a b
    | .app f a, .app g b => do return (← same f g) && (← same a b)
    | .proj s i a, .proj t j b => do return s == t && i == j && (← same a b)
    | .lam n s a i, .lam _ t b _ | .forallE n s a i, .forallE _ t b _ => under n i s t a b
    | .letE n s v a _, .letE _ t w b _ => do
      return (← same v w) && (← same s t) && (← withLetDecl n s v fun x => same (a.instantiate1 x) (b.instantiate1 x))
    | .const a us, .const b vs => do
      if us != vs then return false
      unless a.isInternalDetail && b.isInternalDetail && ((← getEnv).constants.map₂.contains a) do return a == b
      if (← it.alike.get).contains (a, b) then return true
      let (some one, some other) := ((← getEnv).find? a, it.has[b]?) | return false
      unless one.levelParams == other.levelParams && (← same one.type other.type) do return false
      match one.value?, other.value? with
      | some value, some otherValue => unless ← same value otherValue do return false
      | none, none => unless a == b do return false
      | _, _ => return false
      it.alike.modify (·.insert (a, b))
      return true
    | a, b => return a == b
  same := ProofGuard.Stated.same it
  under n i s t a b := do
    return (← same s t) && (← withLocalDecl n i s fun x => same (a.instantiate1 x) (b.instantiate1 x))

/-- What is wrong with `is`, the module's `wanted`. -/
def differs (module : Module) (wanted is : ConstantInfo) : MetaM (Option String) := do
  unless wanted.levelParams == is.levelParams && (← same module wanted.type is.type) do return some "states something else"
  match wanted, is with
  | .thmInfo _, .thmInfo _ | .quotInfo _, .quotInfo _ | .recInfo _, .recInfo _ => return none
  | .axiomInfo a, .axiomInfo b => return if a.isUnsafe == b.isUnsafe then none else some "is another axiom"
  | .defnInfo a, .defnInfo b =>
    return if a.safety == b.safety && (← same module a.value b.value) then none else some "is defined otherwise"
  | .opaqueInfo a, .opaqueInfo b =>
    return if a.isUnsafe == b.isUnsafe && (← same module a.value b.value) then none else some "is defined otherwise"
  | .inductInfo a, .inductInfo b => return if a.ctors == b.ctors && a.numParams == b.numParams then none else some "has other cases"
  | .ctorInfo a, .ctorInfo b => return if a.induct == b.induct && a.cidx == b.cidx then none else some "is another case"
  | _, _ => return some "is of another kind"

/-- Whether `name` is one that Lean makes for itself, such as the equations of a definition, or hangs on a theorem of the file. -/
partial def madeByLean (env : Environment) (name : Name) : Bool :=
  isReservedName env name || ((privateToUserName? name).getD name).isInternalDetail || hangs name.getPrefix
where
  hangs (name : Name) : Bool :=
    !name.isAnonymous && (name.isInternalDetail || ((env.constants.map₂.find? name).any (· matches .thmInfo _)) || hangs name.getPrefix)

/-- What a module holds beside constants is told in lists, and a tactic can add to each: another `+`, another meaning of a word. No question
about a theorem is asked of such a module, only whether its proofs hold ([PROVER-CLEAN]), and these are the lists that could change how
that is read or that stand in for a definition. -/
def meanings : List String := ["instanceExtension", "defaultInstanceExtension", "classExtension", "reducibilityCoreExt", "reducibilityExtraExt",
  "macroAttribute", "termElabAttribute", "commandElabAttribute", "tacticElabAttribute", "simprocExtension", "simprocDeclExt", "implementedByAttr",
  "externAttr", "csimpExtension", "CSimp.ext", "unificationHints", "coeDeclAttr", "aliasExtension", "initExt", "regularInitAttr"]

/-- The first of those lists that is longer or shorter in the module than in `env`, which holds `file` without its tactics. -/
def added (env : Environment) (is : ModuleData) (tactics : Nat) : IO (Option String) := do
  let wanted ← mkModuleData env
  let sizes := fun (data : ModuleData) => data.entries.foldl (init := ({} : NameMap Nat)) fun all (name, entries) => all.insert name entries.size
  let (wanted, is) := (sizes wanted, sizes is)
  for name in (wanted.toList ++ is.toList).map (·.1) |>.eraseDups do
    unless meanings.any fun one => name.toString == one || name.toString.endsWith ("." ++ one) do continue
    let (source, module) := ((wanted.find? name).getD 0 + (if name == Tactic.tacticElabAttribute.ext.ext.name then tactics else 0), (is.find? name).getD 0)
    if source != module then return some s!"the module adds {module} to the list {name}, and the source {source}"
  return none

/-- Why the module isn't that of the source, or nothing. The module as the source has it, with no proof in it, goes to the file `clean`:
the next source is read with that one, in which no tactic of a proof file did anything. -/
def problem (file compiled : String) (name : Name) (clean : Option String) (cOut : Option (String × List Name) := none) : IO (Option String) := do
  let (env, tactics) ← stated file name
  if let some clean := clean then writeModule env clean
  let (is, _) ← readModuleData compiled
  if let some why ← added env is tactics then return some why
  unless is.imports.map (·.module) == env.header.imports.map (·.module) do return some "the module has other imports"
  let module := { has := is.constants.foldl (fun all one => all.insert one.name one) ∅, alike := ← IO.mkRef ∅ : Module }
  let wanted := env.constants.foldStage2 (fun all _ one => all.push one) #[]
  for one in wanted do
    -- What Lean makes for itself is compared where it is used.
    if madeByLean env one.name then continue
    let some it := module.has[one.name]? | return some s!"`{one.name}` is not in the module"
    let (why, _) ← (differs module one it |>.run').toIO { fileName := file, fileMap := default, maxHeartbeats := 0, maxRecDepth := 100000 } { env }
    if let some why := why then return some s!"`{one.name}` {why} in the module"
  for one in is.constants do
    if env.contains one.name then continue
    if one matches .axiomInfo _ then return some s!"the module has an axiom, `{one.name}`, and the source doesn't"
    unless madeByLean env one.name do return some s!"the module has `{one.name}`, and the source doesn't"
  if let some (cPath, skipped) := cOut then
    if env.allImportedModuleNames.all (fun m => m.getRoot != `Lean && !skipped.contains m) then
      if let .ok code := IR.emitC env name then
        IO.FS.writeFile cPath code
  return none

/-- The name by which Lean compiled the module: the private names in it tell. Without one, any name will do. -/
def nameOf (compiled : String) (otherwise : Name) : IO Name := do
  let (is, _) ← readModuleData compiled
  return is.constNames.findSome? moduleOfPrivate |>.getD otherwise
where
  moduleOfPrivate : Name → Option Name
    | .str before _ => moduleOfPrivate before
    | .num before 0 => if privateHeader.isPrefixOf before && before != privateHeader then some (before.replacePrefix privateHeader .anonymous) else moduleOfPrivate before
    | .num before _ => moduleOfPrivate before
    | .anonymous => none

/-- A module that `name` stands on that is neither judged nor Lean's own. What stands below a judged one is asked
when that one is. -/
def unjudged (compiled : String) (judged : List String) : IO (Option Name) := do
  let toolchain := (← findSysroot).toString
  let (is, _) ← readModuleData compiled
  for one in is.imports do
    unless judged.contains one.module.toString || (← findOLean one.module).toString.startsWith toolchain do return one.module
  return none

end ProofGuard.Stated

def main (arguments : List String) : IO UInt32 := do
  initSearchPath (← findSysroot)
  let (clean, arguments) := match arguments with
    | "--clean" :: folder :: rest => (some folder, rest)
    | rest => (none, rest)
  let (cOut, arguments) := match arguments with
    | "--c" :: cPath :: skip :: rest =>
      let skipped := (skip.splitOn ",").filter (!·.isEmpty) |>.map String.toName
      (some (cPath, skipped), rest)
    | rest => (none, rest)
  let file :: name :: compiled :: judged := arguments | IO.eprintln "usage: Stated.lean [--clean FILE] [--c FILE SKIP] SOURCE MODULE COMPILED [JUDGED...]"; return 2
  let why ← try
    ProofGuard.Stated.problem file compiled (← ProofGuard.Stated.nameOf compiled name.toName) clean cOut
  catch e => pure (some s!"{e}")
  let some why := why | do
    unless judged.isEmpty do
      if let some one ← ProofGuard.Stated.unjudged compiled judged then
        IO.eprintln s!"crush: {file}: it stands on {one}, and nobody showed the source of that"
        IO.Process.exit 1
    IO.Process.exit 0
  IO.eprintln s!"crush: {file}: what Lean compiled can't be shown to be this file: {why}"
  IO.Process.exit 1
