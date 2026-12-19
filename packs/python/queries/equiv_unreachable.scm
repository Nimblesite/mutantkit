; An `if False:` body never runs, so its mutants are equivalent unless the block
; has compile-time scope/bytecode effects (`yield`, walrus `:=`, `super`,
; `__class__`, `global`, `nonlocal`) [SCORE-HONEST] [FILTER-EQUIV-RULES].
(if_statement
  condition: (false)
  consequence: (block) @equiv
  (#not-match? @equiv "(\\b(yield|super|__class__|global|nonlocal)\\b|:=)"))
