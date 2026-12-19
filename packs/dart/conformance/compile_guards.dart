// Conformance corpus: Dart type promotion (`is`/`is!`), switch patterns, const map/set
// literals, negated null checks, commented null checks, and string literals mentioning
// `== null` (`[OPERATOR-DEFAULT-SET]`, `[RUNNER-OUTCOME]`).

int textLength(Object x) {
  if (x is String) {
    return x.length;
  }
  return 0;
}

int ternaryType(Object x) => x is String ? x.length : 0;

int notNullType(String? label) {
  if (label is! Null) {
    return label.length;
  }
  return 0;
}

int commentedNull(String? label) {
  if (label == /* comment */ null) return 0;
  return label.length;
}

int switchExpr(bool b) => switch (b) { true => 1, false => 2 };

int switchStmt(bool b) {
  switch (b) {
    case true:
      return 1;
    case false:
      return 2;
  }
}

const boolMap = {true: 1, false: 2};
const boolSet = {true, false};
const boolValueMap = {1: true, 2: false};

int negatedNull(String? s) {
  if (!(s == null)) {
    return s.length;
  }
  return 0;
}

int negatedType(Object x) {
  if (!(x is String)) {
    return 0;
  }
  return x.length;
}

int stringMentioningNull(String s, int a) {
  if (s == 'x == null' && a > 0) {
    return 1;
  }
  return 0;
}
