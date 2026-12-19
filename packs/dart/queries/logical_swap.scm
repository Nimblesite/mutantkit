; `a != null && a.b` compiles only in that order and with that connective, so it is left alone.
((logical_and_expression "&&" @op) @both
  (#not-match? @both "[!=]=\\s*null\\b|\\bnull\\s*[!=]="))
((logical_or_expression "||" @op) @both
  (#not-match? @both "[!=]=\\s*null\\b|\\bnull\\s*[!=]="))
