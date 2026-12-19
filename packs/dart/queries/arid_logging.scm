; Anchored #match? runs only on leaf (identifier) AST nodes (function/object/property names),
; never on arbitrary source text, string literals, or comments (`[FILTER-ARID]`).
(expression_statement
  (call_expression
    function: (identifier) @fn
    (#match? @fn "^(print|debugPrint|log)$"))) @arid
(expression_statement
  (call_expression
    function: (member_expression
      object: (identifier) @obj
      property: (identifier) @prop)
    (#match? @obj "^(logger|log|developer)$")
    (#match? @prop "^(log|trace|debug|info|warn|warning|fine|finer|finest|severe|shout|config)$"))) @arid
