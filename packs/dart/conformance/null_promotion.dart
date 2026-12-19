// Conformance corpus: code that compiles only because a null check promotes a variable, or a fallback makes a
// value non-null. Under sound null safety a mutant of that check or fallback does not compile, so the default set
// leaves it alone [OPERATOR-DEFAULT-SET] [RUNNER-OUTCOME].

class Options {
  Options({List<String>? tags, int? level, Map<String, int>? data})
      : tags = tags ?? [],
        level = level ?? 1,
        data = data ?? {};

  final List<String> tags;
  final int level;
  final Map<String, int> data;

  Options copyWith({List<String>? tags, int? level}) =>
      Options(tags: tags ?? this.tags, level: level ?? this.level, data: data);
}

int width(String? label) {
  if (label == null) {
    throw StateError('no label');
  }
  return label.length;
}

int size(Map<String, int>? data) {
  if (data == null || data.isEmpty) return 0;
  return data.length;
}

bool labelled(String? label) => label != null && label.isNotEmpty;

int pick(String? label, int fallback) => null == label ? fallback : label.length;

int scale(int a, int b) => a * b;

double ratio(int a, int b) => a / b;

int longest(List<String>? items) {
  final count = items?.length ?? 0;
  return count > 3 ? count : 3;
}
