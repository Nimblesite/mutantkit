((equality_expression operator: (equality_operator) @op) @cmp
  (#match? @cmp "[!=]=\\s*null\\b|\\bnull\\s*[!=]="))
