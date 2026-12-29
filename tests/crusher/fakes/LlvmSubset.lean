-- The least of a model of compiled code, with the names that the check knows compiled code by. No proof rests on it but the planted ones.
namespace LlvmSubset
inductive Val where
  | int (v : Int)
  | ptr (block off : Nat)
  | pair (value : Int) (flags : List Bool)
  | poison
  deriving DecidableEq, Repr
inductive Instr where
  | const (reg : Nat) (value : Int)
  | add (reg one other : Nat)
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
  | noFunction | noBlock | noValue
  deriving DecidableEq
def get (known : List (Nat × Val)) (reg : Nat) : Except Fault Val := match known.lookup reg with | some value => .ok value | none => .error .noValue
def steps : List Instr → List (Nat × Val) → Except Fault (List (Nat × Val))
  | [], known => .ok known
  | .const reg value :: rest, known => steps rest ((reg, .int value) :: known)
  | .add reg one other :: rest, known => match get known one, get known other with
    | .ok (.int a), .ok (.int b) => steps rest ((reg, .int (a + b)) :: known)
    | _, _ => .error .noValue
def runFn (m : Module) (_fuel index : Nat) (args : List Val) (st : St) : Except Fault (Val × St) := match m.funcs[index]? with
  | none => .error .noFunction
  | some f => match f.blocks with
    | [] => .error .noBlock
    | entry :: _ => match steps entry.body (entry.params.zip args) with
      | .error why => .error why
      | .ok known => match entry.term with
        | .ret none => .ok (.int 0, st)
        | .ret (some reg) => (get known reg).map (·, st)
end LlvmSubset
