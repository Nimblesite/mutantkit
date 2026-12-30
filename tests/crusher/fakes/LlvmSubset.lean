-- The least of a model of compiled code, with the names that the check knows compiled code by. No proof rests on it but the planted ones.
namespace LlvmSubset
inductive Val where
  | int (v : Int)
  | ptr (block off : Nat)
  | pair (value : Int) (flags : List Bool)
  | poison
  deriving DecidableEq, Repr
inductive Ty where
  | int (bits : Nat)
inductive Pred where
  | eq | sgt
inductive Instr where
  | const (reg : Nat) (value : Int)
  | add (reg one other : Nat)
  | icmp (reg : Nat) (pred : Pred) (ty : Ty) (one other : Nat)
  | select (reg condition whenTrue whenFalse : Nat)
  | last (reg : Nat)
inductive Term where
  | ret (reg : Option Nat)
structure Block where
  params : List Nat
  body : List Instr
  term : Term
structure Func where
  blocks : List Block
structure Module where
  funcs : List Func
structure St where
  written : List Int
  deriving DecidableEq
def St.empty : St := ⟨[]⟩
inductive Fault where
  | noFunction | noBlock | noValue | fuel | badArguments
  deriving DecidableEq
def get (known : List (Nat × Val)) (reg : Nat) : Except Fault Val := match known.lookup reg with | some value => .ok value | none => .error .noValue
def steps (past : List Int) : List Instr → List (Nat × Val) → Except Fault (List (Nat × Val))
  | [], known => .ok known
  | .const reg value :: rest, known => steps past rest ((reg, .int value) :: known)
  | .add reg one other :: rest, known => match get known one, get known other with
    | .ok (.int a), .ok (.int b) => steps past rest ((reg, .int (a + b)) :: known)
    | _, _ => .error .noValue
  | .icmp reg pred (.int bits) one other :: rest, known => match get known one, get known other, bits with
    | .ok (.int a), .ok (.int b), 64 => steps past rest ((reg, .int (if (match pred with | .eq => decide (a = b) | .sgt => decide (a > b)) then 1 else 0)) :: known)
    | _, _, _ => .error .noValue
  | .select reg condition whenTrue whenFalse :: rest, known => match get known condition with
    | .ok (.int a) => match get known (if a = 0 then whenFalse else whenTrue) with
      | .ok value => steps past rest ((reg, value) :: known)
      | .error why => .error why
    | _ => .error .noValue
  | .last reg :: rest, known => match past with
    | value :: _ => steps past rest ((reg, .int value) :: known)
    | [] => .error .noValue
abbrev CallFn := Nat → List Val → St → Except Fault (Val × St)
def noCalls : CallFn := fun _ _ _ => .error .noFunction
def runBlocks (_call : CallFn) (_depth : Nat) (_f : Func) : Nat → Block → List (Nat × Val) → St → Except Fault (Val × St)
  | 0, _, _, _ => .error .fuel
  | _ + 1, block, given, st => match steps st.written block.body given with
    | .error why => .error why
    | .ok known => match block.term with
      | .ret none => .ok (.int 0, st)
      | .ret (some reg) => (get known reg).map (·, st)
def runFn (m : Module) (fuel index : Nat) (args : List Val) (st : St) : Except Fault (Val × St) := if fuel = 0 then .error .fuel else match m.funcs[index]? with
  | none => .error .noFunction
  | some f => match f.blocks with
    | [] => .error .noBlock
    | entry :: _ => if entry.params.length ≠ args.length then .error .badArguments else runBlocks noCalls fuel f 1 entry (entry.params.zip args) st
/-- A function that calls nothing, from the empty memory. -/
def runLeaf (m : Module) (index : Nat) (args : List Val) : Except Fault Val := match m.funcs[index]? with
  | some ⟨entry :: rest⟩ => (runBlocks noCalls 4 ⟨entry :: rest⟩ 16 entry (entry.params.zip args) St.empty).map (·.1)
  | _ => .error .noFunction
end LlvmSubset
