; An `if False:` body never runs, so its mutants are equivalent unless the block
; has compile-time scope/bytecode effects (`yield`, walrus `:=`, `super`,
; `__class__`, `global`, `nonlocal`) [SCORE-HONEST] [FILTER-EQUIV-RULES].
; Using #not-match? on the block is intentionally conservative: if a string literal or
; comment inside the dead block mentions one of these words, MutantKit declines to skip
; the block as equivalent (never hiding a live mutant).
(if_statement
  condition: (false)
  consequence: (block) @equiv
  (#not-match? @equiv "(\\b(yield|super|__class__|global|nonlocal)\\b|:=)"))
