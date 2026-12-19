; Anchored #match? runs only on (string_literal) AST nodes (tree-sitter-dart uses one
; node kind for empty and non-empty strings, so this matches only empty literal tokens —
; never comments or surrounding expressions).
((string_literal) @lit
  (#match? @lit "^(''|\"\")$"))
