; Switch patterns and const map keys / set elements cannot flip `true`/`false` without
; non-exhaustive switch or duplicate const key/element compile errors (`[OPERATOR-DEFAULT-SET]`).
(switch_expression_case (_) @ex "=>")
(switch_statement_case "case" (_) @ex ":")
(constant_pattern) @ex
(map_element key: (_) @ex)
(set_or_map_literal [(true) (false)] @ex)
