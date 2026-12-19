; A condition that compares with null promotes its variable, so forcing it does not compile: dart/null.check-force.
((if_statement "(" . condition: (_) @cond . ")" consequence: (_))
  (#not-match? @cond "[!=]=\\s*null\\b|\\bnull\\s*[!=]="))
((conditional_expression (_) @cond "?" consequence: (_) ":" alternative: (_))
  (#not-match? @cond "[!=]=\\s*null\\b|\\bnull\\s*[!=]="))
