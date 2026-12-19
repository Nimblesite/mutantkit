// Conformance corpus: core arithmetic, relational, logical, unary, assignment, and boolean ops.

final int topBaseline = 10 + 5;

class Calculator {
  int _acc = 0;

  int get accumulator => _acc;
  set accumulator(int value) {
    _acc = value - 1;
  }

  int arithmetic(int a, int b) {
    var total = a + b;
    total -= a - b;
    total *= a * b;
    total ~/= 1;
    var exact = a / b;
    var rem = a % b;
    var trunc = a ~/ b;
    total += rem;
    var divAssign = exact;
    divAssign /= 2;
    var modAssign = total;
    modAssign %= 7;
    ++total;
    modAssign--;
    return total + trunc + divAssign.toInt() + modAssign;
  }

  bool compareAndLogic(int x, int y, bool active) {
    final lt = x < y;
    final lte = x <= y;
    final gt = x > y;
    final gte = x >= y;
    final eq = x == y;
    final neq = x != y;
    final neg = !active;
    final flipped = -x;
    final masked = ~x;
    final combined = (lt && lte) || (gt && gte) || (eq && neq);
    return combined && neg && flipped < masked ? true : false;
  }
}
