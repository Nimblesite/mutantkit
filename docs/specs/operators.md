# The catalogue of mutations

Every kind of change MutantKit makes or means to make, and why. The [framework spec](framework.md#replace-remove-add-operator-kinds) says how an operator is named; this page says which exist.

## What must be there [OPERATOR-CATALOGUE]

The full set is on by default, because each kind catches what the others miss: tools with different sets disagree and none contains the rest ([Kintis2017]), and picking a few operators has not been shown to beat choosing at random ([Gopinath2016]). A small set is cheaper, and it leaves questions unasked.

What each generator in this repository makes on 28 December 2026. **Yes**: made, and run by that generator's tests. For C those tests check that the mutants compile, and few of them by name. **New**: in the code, and no test checks one of its mutants yet, so it is not relied on. **No**: not built. The report counts the mutants made of each kind, so a kind that made none on this code is visible.

| Kind | Change | Osprey | C | Python | AnTT | Research |
| --- | --- | --- | --- | --- | --- | --- |
| Change an arithmetic operator | `a + b` → `a - b` | Yes | Yes | Yes | New | [Offutt1996] |
| Move a boundary | `a < b` → `a <= b` | Yes | Yes | Yes | No | [Offutt1996], [Shi2026] |
| Negate a comparison | `a < b` → `a >= b` | Yes | Yes | Yes | No | [Offutt1996] |
| Reverse a comparison | `a < b` → `a > b` | Yes | No | No | No | [Offutt1996] |
| Change a logical operator | `a && b` → `a \|\| b` | Yes | Yes | Yes | Yes | [Offutt1996] |
| Flip a truth value | `true` → `false` | Yes | Yes | Yes | Yes | [Amaral2026] |
| Swap a constructor | `add` → `sub`, another of the same type | No | No | No | Yes | [Celik2019] |
| Remove a unary operator | `!a` → `a` | Yes | Yes | Yes | No | [Amaral2026] |
| Force a condition | `if c` → `if true`, → `if false` | No | Yes | Yes | Yes | [Coles2016] |
| Remove an unused call | `log(x)` → nothing | No | Yes | Yes | No | [Coles2016] |
| Return a constant | the result → the type's default, and other fixed values | No | Yes | No | No | [Coles2016], [VeraPerez2018] |
| Remove an operand | `a + b` → `a`, → `b` | New | No | No | No | [Amaral2026] |
| Add a unary operator | `a` → `!a`, → `-a` | New (`!` only) | No | No | No | [Offutt1996], [Petrovic2018] |
| Change a constant | `n` → `0`, `1`, `n + 1`, `n - 1` | New | No | No | Yes | [Amaral2026] |
| Swap inputs | a parameter → another of the same type | New | No | No | Yes | [Amaral2026] |
| Swap arguments | `f(a, b)` → `f(b, a)` | New | No | No | No | [Amaral2026] |
| Replace a call by an argument | `f(a)` → `a` | New | No | No | No | [Amaral2026] |
| Add an arithmetic operator | `a` → `a + 1`, → `a - 1` | No | No | No | No | [Offutt1996] |
| Remove a statement, a branch or a guard | the construct → nothing | No | No | No | No | [Amaral2026], [Petrovic2018] |
| Reorder statements | `s; t` → `t; s` | No | No | No | No | None read yet |
| Remove the whole body | the body → a constant, or an argument handed back | No | No | No | No | [VeraPerez2018] |
| Change several functions together | each named function made useless, then pairs of small changes | No | No | No | No | [Jia2009], [Wong2020] |

**Not true yet:** the new kinds, and some older ones, are still off unless named. Turning them on, and refusing zero survivors when one is off, is in the [checklist](../plans/crusher-checklist.md).

A new language or prover brings its own kinds beside these, in its generator's namespace ([MODEL-OPERATOR]). A kind that makes only mutants that do not compile says nothing about the checks: a generator that knows the types offers an edit only where the result type-checks ([GENERATOR-PARSER]).

Redundant mutants are kept, and the report can also give the score without them ([SCORE-SUBSUMED]). Dropping them early would hide which check missed what.
