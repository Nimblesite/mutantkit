/- [PROVER-GIVEN] Whether a source file defines a function of a name: what the comment of an assumption names has to be code, so a word in a
comment, a string or a macro, a keyword and a call are none. This reads the file into words as its language has them, and looks for the
shape that a definition has there.

`defines FILE NAME`: exit 0 when it does, 1 when it doesn't, 2 when nothing here reads that language. -/

namespace Defines

/-- A word, a string, or a run of signs, and whether it is the first of its line. -/
structure Token where
  text : String
  word : Bool
  first : Bool

inductive Language where
  | c | rust | lean | osprey | layout | python | script
  deriving BEq

def language? (file : String) : Option Language :=
  match (file.splitOn ".").getLast? with
  | some "c" | some "h" => some .c
  | some "rs" => some .rust
  | some "lean" => some .lean
  | some "osp" => some .osprey
  | some "ospml" => some .layout
  | some "py" => some .python
  | some "ts" | some "js" | some "mjs" => some .script
  | _ => none

/-- How a comment starts that ends with its line, and how one starts and ends that doesn't. -/
def Language.line : Language → List String
  | .lean => ["--"] | .python => ["#"] | _ => ["//"]
def Language.block : Language → List (String × String)
  | .lean => [("/-", "-/")] | .layout => [("(*", "*)")] | .python => [] | _ => [("/*", "*/")]
def Language.nests : Language → Bool
  | .rust | .lean | .layout => true | _ => false

def starts (rest : List Char) (with_ : String) : Bool := with_.toList.isPrefixOf rest

/-- What follows a comment whose start `rest` is behind. A comment without an end takes the rest of the file. -/
partial def afterBlock (nests : Bool) (start stop : String) (deep : Nat) (rest : List Char) : List Char :=
  match rest with
  | [] => []
  | _ :: later =>
    if starts rest stop then
      let rest := rest.drop stop.length
      if deep ≤ 1 then rest else afterBlock nests start stop (deep - 1) rest
    else if nests && starts rest start then afterBlock nests start stop (deep + 1) (rest.drop start.length)
    else afterBlock nests start stop deep later

/-- What follows a string that ends with `stop`. -/
partial def afterText (escapes : Bool) (stop : String) (rest : List Char) : List Char :=
  match rest with
  | [] => []
  | '\\' :: _ :: later => if escapes then afterText escapes stop later else afterText escapes stop rest.tail
  | _ :: later => if starts rest stop then rest.drop stop.length else afterText escapes stop later

/-- What follows a line of the C preprocessor, which a `\` carries on. -/
partial def afterLine (carries : Bool) (rest : List Char) : List Char :=
  match rest with
  | [] => []
  | '\\' :: '\n' :: later => if carries then afterLine carries later else '\n' :: later
  | '\n' :: _ => rest
  | _ :: later => afterLine carries later

def inWord (c : Char) : Bool := c.isAlphanum || c == '_' || c.val > 127
def isSign (c : Char) : Bool := "=<>!+-*/|&^%:.?@~$".toList.contains c

/-- The words of a file, without its comments. -/
partial def tokens (it : Language) (rest : List Char) (first : Bool) (found : Array Token) : Array Token :=
  match rest with
  | [] => found
  | c :: later =>
    let text := fun (rest : List Char) => tokens it rest false (found.push { text := "\"", word := false, first })
    if c == '\n' then tokens it later true found
    else if c.isWhitespace then tokens it later first found
    else if it == .c && c == '#' && first then tokens it (afterLine true rest) first found
    else if it.line.any (starts rest) then tokens it (afterLine false rest) first found
    else if let some (start, stop) := it.block.find? (starts rest ·.1) then
      tokens it (afterBlock it.nests start stop 1 (rest.drop start.length)) first found
    else if it == .python && (starts rest "\"\"\"" || starts rest "'''") then text (afterText true (String.mk (rest.take 3)) (rest.drop 3))
    else if it == .rust && c == 'r' && (later.dropWhile (· == '#')).head? == some '"' then
      let marks := later.takeWhile (· == '#')
      text (afterText false (String.mk ('"' :: marks)) (later.drop (marks.length + 1)))
    else if c == '"' then text (afterText true "\"" later)
    else if c == '`' && it == .script then text (afterText true "`" later)
    -- `'a` is a lifetime of Rust or a type of Osprey, and `x'` a name of Lean: only `'a'` and `'\n'` are characters there.
    else if c == '\'' && [Language.c, .python, .script].contains it then text (afterText true "'" later)
    else if c == '\'' then match later with
      | '\\' :: _ :: later => text (afterText true "'" later)
      | _ :: '\'' :: later => text later
      | _ => tokens it later false found
    else if inWord c then
      let word := rest.takeWhile fun c => inWord c || (it == .lean && (c == '.' || c == '\''))
      tokens it (rest.drop word.length) false (found.push { text := String.mk word, word := true, first })
    else if isSign c then
      let signs := rest.takeWhile isSign
      tokens it (rest.drop signs.length) false (found.push { text := String.mk signs, word := false, first })
    else tokens it later false (found.push { text := c.toString, word := false, first })

/-- What follows the bracket that closes the one that `rest` stands behind. -/
def afterBracket : Nat → List Token → List Token
  | _, [] => []
  | deep, one :: rest =>
    if one.text == "(" then afterBracket (deep + 1) rest
    else if one.text == ")" then if deep == 0 then rest else afterBracket (deep - 1) rest
    else afterBracket deep rest

/-- Whether a body comes after the parameters of a C function: only attributes may stand before it. -/
partial def hasBody (rest : List Token) : Bool :=
  match rest with
  | [] => false
  | one :: rest => if one.text == "{" then true else if one.text == "(" then hasBody (afterBracket 0 rest) else one.word && hasBody rest

/-- The words of C that a bracket and a block can follow, and that define nothing. -/
def controls : List String := ["if", "for", "while", "switch", "return", "sizeof", "do", "else", "defined", "__attribute__", "_Alignas", "_Static_assert"]

/-- `name (…) {` outside any block. The block of `extern "C"` is none. -/
partial def inC (name : String) (deep : Nat) (before : Option Token) (rest : List Token) : Bool :=
  match rest with
  | [] => false
  | one :: later =>
    let deep := if one.text == "{" then (if before.any (·.text == "\"") then deep else deep + 1) else if one.text == "}" then deep - 1 else deep
    (deep == 0 && one.word && one.text == name && !controls.contains name && match later with
      | next :: later => next.text == "(" && hasBody (afterBracket 0 later)
      | [] => false) || inC name deep (some one) later

/-- `word name`, for one of the `words` that a definition starts with. -/
def behind (words : List String) (same : String → Bool) : List Token → Bool
  | one :: next :: rest => (one.word && words.contains one.text && next.word && same next.text) || behind words same (next :: rest)
  | _ => false

/-- `name parameters =` at the start of a line. A name without a parameter is a value. -/
partial def inLayout (name : String) (rest : List Token) : Bool :=
  match rest with
  | [] => false
  | one :: later =>
    let (named, after) := if one.text == "export" then (later.head?.getD one, later.tail) else (one, later)
    (one.first && named.word && named.text == name && match after with
      | next :: _ => !next.first && (next.word || next.text == "(") && equals after
      | [] => false) || inLayout name later
where
  equals (rest : List Token) : Bool :=
    match rest with
    | [] => false
    | one :: rest => if one.text == "=" then true else if one.first then false else if one.text == "(" then equals (afterBracket 0 rest) else one.word && equals rest

def defines (it : Language) (source name : String) : Bool :=
  let all := (tokens it source.toList true #[]).toList
  match it with
  | .c => inC name 0 none all
  | .rust | .osprey => behind ["fn"] (· == name) all
  | .python => behind ["def"] (· == name) all
  | .script => behind ["function"] (· == name) all
  | .lean => behind ["def", "abbrev", "theorem", "lemma", "instance"] (fun one => one == name || one.endsWith ("." ++ name)) all
  | .layout => inLayout name all || behind ["fn"] (· == name) all

end Defines

def main (arguments : List String) : IO UInt32 := do
  let [file, name] := arguments | IO.eprintln "usage: defines FILE NAME"; return 2
  let some it := Defines.language? file | return 2
  return if Defines.defines it (← IO.FS.readFile file) name then 0 else 1
