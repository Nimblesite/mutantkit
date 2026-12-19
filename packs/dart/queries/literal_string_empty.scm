((string_literal) @lit
  (#not-match? @lit "^(r?''|r?\"\"|r?''''''|r?\"\"\"\"\"\")$")
  (#not-match? @lit "\\$"))
