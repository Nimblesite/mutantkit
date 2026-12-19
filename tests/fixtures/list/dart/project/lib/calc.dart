int add(int a, int b) => a + b;

bool big(int x) {
  if (x > 10 && x != 99) {
    return true;
  }
  print('small');
  return false;
}

String? name(String? s) => s ?? 'none';
