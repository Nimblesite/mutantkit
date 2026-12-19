// Conformance corpus: Dart null-safety, collections, strings, conditionals, calls, and async.

void notify(Object value) {}
Future<void> flush() async {}
int compute(int n) => n;

class Pipeline {
  String inspect(String? label, List<String>? items, bool flag, Object? raw) {
    final chosen = label ?? 'fallback';
    final chained = label ?? chosen ?? 'tail';
    final len = label?.length;
    final firstChar = items?[0];
    final forced = label!;
    String? cached;
    cached ??= 'warm';

    final empty = (items ?? []).isEmpty;
    final populated = (items ?? ['a']).isNotEmpty;
    final head = (items ?? ['x']).first;
    final tail = (items ?? ['y']).last;

    final blankSingle = '';
    final blankDouble = "";
    final word = 'ready';
    final interpolated = 'count=$len';

    if (flag) {
      notify(chosen);
    }
    if (flag) notify(chained);
    final kept = compute(forced.length);
    if (raw case final String matched) {
      notify(matched);
    }

    final pick = empty && populated ? head : tail;
    return '$pick:$firstChar:$cached:$blankSingle:$blankDouble:$word:$interpolated:$kept';
  }

  Future<int> runAsync(Future<int> pending) async {
    await flush();
    return await pending;
  }
}
