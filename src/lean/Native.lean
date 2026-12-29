import Sampling
/-! [PROVER-NATIVE] The functions that the statements of a proof file run, as C for the toolchain's own compiler.

Lean runs an imported definition by reading its compiled form one instruction at a time. A statement about emitted code runs a whole
machine that way, thousands of times. This prints the very same compiled form as C, so that Lean calls machine code instead. It
changes no question and no answer, only how long one takes.

  LEAN_PATH=<compiled modules> native <proof module> > <proofs>.c
prints nothing when there is no function to run. -/

open Lean IR Breaks

namespace Native

/-- The functions and constants that `body` names. -/
partial def named (body : FnBody) (found : Array Name := #[]) : Array Name :=
  match body with
  | .vdecl _ _ value rest => named rest <| match value with
    | .fap name _ | .pap name _ => found.push name
    | _ => found
  | .jdecl _ _ value rest => named rest (named value found)
  | .case _ _ _ ways => ways.foldl (fun found way => named way.body found) found
  | body => if body.isTerminal then found else named body.body found

/-- What a walk over the definitions knows: those that it came to, whether each can be compiled, and the ones to compile, each after
everything that it names, because a constant is worked out when the program is loaded. -/
structure Walk where
  seen : NameMap Bool := {}
  order : Array Decl := #[]

/-- Takes `name` and what it names. A definition goes back to Lean's interpreter when it is no plain function, or names one that did. -/
partial def visit (env : Environment) (left : Name → Bool) (name : Name) : StateM Walk Bool := do
  if let some known := (← get).seen.find? name then return known
  -- What builds syntax or prints a value serves whoever writes the proof. No statement runs it, and it is most of what there is.
  if [`Lean, ``Std.Format].any (·.isPrefixOf name) then return false
  unless ownModule env name || (name matches .str _ "_boxed" && ownModule env name.getPrefix) do return true
  -- A definition that comes back to itself is held up by nothing but what else it names.
  modify fun walk => { walk with seen := walk.seen.insert name true }
  let fits ← match findEnvDecl env name with
    | some (.fdecl _ _ _ body _) =>
      if left name || hasInitAttr env name || isIOUnitInitFn env name then pure false else
        (named body).foldlM (fun fits one => return (← visit env left one) && fits) true
    | _ => pure false
  modify fun walk => { walk with seen := walk.seen.insert name fits }
  if fits then if let some decl := findEnvDecl env name then modify fun walk => { walk with order := walk.order.push decl }
  return fits

/-- The definitions to compile. One that turned out not to fit takes everything that names it along, until nothing changes: two
functions can call each other. -/
partial def chosen (env : Environment) (names : List Name) (bad : NameSet := {}) : Array Decl :=
  let (_, walk) := (names.forM fun name => discard <| visit env bad.contains name).run {}
  let kept := walk.order.foldl (fun kept decl => kept.insert decl.name) ({} : NameSet)
  let broken := walk.order.filter fun decl => (match decl with | .fdecl _ _ _ body _ => named body | _ => #[]).any fun one =>
    walk.seen.find? one == some false || walk.seen.contains one && ownModule env one && !kept.contains one
  if broken.isEmpty then walk.order else chosen env names (broken.foldl (fun bad decl => bad.insert decl.name) bad)

/-- A module that only holds values, such as the code that a compiler emitted: every break of it is a new value, and none is run. -/
def holdsValues (env : Environment) (module : ModuleIdx) : Bool :=
  !(declMapExt.getModuleEntries env module).any fun decl => !decl.params.isEmpty

/-- Every compiled definition of the modules behind the proof file that are not Lean's own. Those of the proof file itself are short,
and without them all the proof files of one library ask for the same machine code. -/
def ours (env : Environment) (proofs : Name) : List Name :=
  (env.header.moduleNames.toList.zipIdx.filter fun (module, at_) => module != proofs && !holdsValues env at_).flatMap fun (_, at_) =>
    ((declMapExt.getModuleEntries env at_).toList.map (·.name)).filter fun name => name != `main && ownModule env name

/-- The C file. `initialize_<module>` works out the constants; the modules that it asks for are in the same file, or in Lean itself. -/
def written (env : Environment) (proofs module : Name) : Except String String := do
  let decls := chosen env (ours env proofs)
  if decls.isEmpty then return ""
  let text ← emitC (decls.foldl declMapExt.addEntry env) module
  let ready := env.imports.toList.map fun one =>
    s!"LEAN_EXPORT lean_object* {mkModuleInitializationFunctionName one.module}(uint8_t builtin, lean_object* w) \{ return lean_io_result_mk_ok(lean_box(0)); }\n"
  return text ++ String.join ready

end Native

unsafe def main (args : List String) : IO UInt32 := do
  let [module] := args | IO.eprintln "usage: native <proof module>"; return 2
  initSearchPath (← findSysroot)
  let env ← importModules #[{ module := module.toName }] {}
  match Native.written env module.toName `Runs with
  | .ok text => IO.print text; return 0
  | .error why => IO.eprintln why; return 1
