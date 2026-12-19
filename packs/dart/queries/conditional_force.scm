; Promotion checks (`== null`, `is`/`is!`) are excluded structurally via exclude_promotion.scm.
(if_statement "(" . condition: (_) @cond . ")" consequence: (_))
(conditional_expression (_) @cond "?" consequence: (_) ":" alternative: (_))
