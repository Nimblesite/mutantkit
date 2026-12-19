; An `if False:` body never runs, so its mutants are equivalent. A `yield` anywhere
; in it still makes the function a generator, so such a block is not covered.
(if_statement
  condition: (false)
  consequence: (block) @equiv
  (#not-match? @equiv "\\byield\\b"))
