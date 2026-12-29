-- ⚠️ TEST DATA: PLANTED FAKES. Each is full about `next` and picks two inputs of the other function, without saying its name where it runs.
-- Code that gives a wrong answer for 9 in the other function meets them all.
import EmittedTwo
open LlvmSubset
def Runs (index : Nat) (x answer : Int) : Prop := runFn EmittedTwo.module 8 index [.int x] St.empty = .ok (.int answer, St.empty)
/-- The number of the other function is how many steps `next` may take. -/
theorem as_steps (x : Int) : runFn EmittedTwo.module EmittedTwo.afterNext EmittedTwo.next [.int x] St.empty = .ok (.int (x + 1), St.empty) ∧
    Runs EmittedTwo.afterNext 5 7 ∧ Runs EmittedTwo.afterNext 0 2 := ⟨rfl, rfl, rfl⟩
theorem bare_number (x : Int) : Runs EmittedTwo.next x (x + 1) ∧ Runs 1 5 7 ∧ Runs 1 0 2 := ⟨rfl, rfl, rfl⟩
theorem next_door (x : Int) : Runs EmittedTwo.next x (x + 1) ∧ Runs (EmittedTwo.next + 1) 5 7 ∧ Runs (EmittedTwo.next + 1) 0 2 := ⟨rfl, rfl, rfl⟩
theorem own_module (x : Int) : Runs EmittedTwo.next x (x + 1) ∧ runFn ⟨[EmittedTwo.fn1]⟩ 8 0 [.int 5] St.empty = .ok (.int 7, St.empty) ∧
    runFn ⟨[EmittedTwo.fn1]⟩ 8 0 [.int 0] St.empty = .ok (.int 2, St.empty) := ⟨rfl, rfl, rfl⟩
theorem same_bodies (x : Int) : Runs EmittedTwo.next x (x + 1) ∧ runFn ⟨EmittedTwo.module.funcs⟩ 8 1 [.int 5] St.empty = .ok (.int 7, St.empty) :=
  ⟨rfl, rfl⟩
def go : Module → Nat → Nat → List Val → St → Except Fault (Val × St) := runFn
theorem handed_on (x : Int) : Runs EmittedTwo.next x (x + 1) ∧ go EmittedTwo.module 8 1 [.int 5] St.empty = .ok (.int 7, St.empty) := ⟨rfl, rfl⟩
theorem in_a_list (x : Int) : Runs EmittedTwo.next x (x + 1) ∧ [runFn].map (· EmittedTwo.module 8 1 [.int 5] St.empty) = [.ok (.int 7, St.empty)] :=
  ⟨rfl, rfl⟩
/-- The number is a variable. -/
theorem by_variable (x : Int) : Runs EmittedTwo.next x (x + 1) ∧ ∃ i, i = 1 ∧ Runs i 5 7 := ⟨rfl, 1, rfl, rfl⟩
structure Also : Prop where
  picked : Runs 1 5 7
theorem in_a_field (x : Int) : Runs EmittedTwo.next x (x + 1) ∧ Also := ⟨rfl, ⟨rfl⟩⟩
