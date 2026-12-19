; Structural AST include_query for dart/null.check-force: matches any equality comparison
; against a `null_literal` node inside the condition expression (never matching text inside
; string literals or breaking on inline comments).
(equality_expression (null_literal)) @inc
