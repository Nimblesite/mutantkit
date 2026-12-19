; A comparison with null promotes its variable, so negating it does not compile: dart/null.check-negate.
((equality_expression operator: (equality_operator) @op) @cmp
  (#not-match? @cmp "[!=]=\\s*null\\b|\\bnull\\s*[!=]="))
(relational_expression operator: (relational_operator) @op)
