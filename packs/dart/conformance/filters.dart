// Conformance corpus: arid rules, unreachable equivalence, and suppression directives.

import 'package:example/foo.dart';
export 'src/bar.dart';
part 'src/baz.dart';

void print(Object? message) {}
void debugPrint(String message) {}
void record(int a, int b) {}

class Logger {
  void info(String msg) {}
}

class Audited {
  final Logger logger = Logger();

  @Deprecated('use process instead')
  int legacy(int x) {
    return-x;
  }

  int process(int a, int b) {
    print('starting ${a + b}');
    debugPrint('trace');
    logger.info('running');
    assert(a >= 0);

    // mutantkit: ignore core/arithmetic.swap -- intentional offset
    final kept = a + b;

    // mutantkit: ignore core/arithmetic.swap -- block comment separated
    /* multi-line
       block comment before code */
    final afterBlock = a - b;

    // mutantkit: ignore core/arithmetic.swap -- stacked first
    // mutantkit: ignore core/relational.boundary -- stacked second
    // ordinary explanation comment between directives and code
    final stacked = a + b < 100;

    final trailing = a - b; // mutantkit: ignore core/arithmetic.swap -- inline reason

    record(
      a,
      b,
    ); // mutantkit: ignore core/call.remove -- multiline trailing

    final decoy = '// mutantkit: ignore all -- text inside string is not a comment';
    final live = a * b;

    if (false) {
      final dead = a + b;
      return dead;
    }

    return stacked ? kept + afterBlock + live + decoy.length : trailing;
  }

  @override
  String toString() => 'Audited(${1 + 2})';
}
