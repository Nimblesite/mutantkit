; Null comparisons and `is`/`is!` type tests promote variables under sound null safety,
; so default-set operators leave expressions containing them alone (`[OPERATOR-DEFAULT-SET]`).
(equality_expression (null_literal)) @ex
(type_test_expression) @ex
