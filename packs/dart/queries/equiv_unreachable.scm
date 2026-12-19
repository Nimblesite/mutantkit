; An `if (false) { ... }` block never runs [FILTER-EQUIV-RULES] [SCORE-HONEST].
(if_statement
  "(" .
  condition: (false) .
  ")"
  consequence: (block) @equiv)
