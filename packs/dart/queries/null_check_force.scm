((if_statement "(" . condition: (_) @cond . ")" consequence: (_))
  (#match? @cond "[!=]=\\s*null\\b|\\bnull\\s*[!=]="))
((conditional_expression (_) @cond "?" consequence: (_) ":" alternative: (_))
  (#match? @cond "[!=]=\\s*null\\b|\\bnull\\s*[!=]="))
