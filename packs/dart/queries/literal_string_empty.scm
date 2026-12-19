; Anchored #not-match? runs only on (string_literal) AST nodes (tree-sitter-dart does not
; distinguish empty vs non-empty string literals by node kind, and skips `$` interpolation
; tokens inside string literals only — never comments or surrounding expressions).
((string_literal) @lit
  (#not-match? @lit "^(r?''|r?\"\"|r?''''''|r?\"\"\"\"\"\")$")
  (#not-match? @lit "\\$"))
