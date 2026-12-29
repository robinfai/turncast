import 'dart:typed_data';

// This is a display-only alignment. It never supplies a semantic score.
List<({String text, bool shared})> alignWords(
  String suggestion,
  String actual,
) {
  final token = RegExp(r'[a-zA-Z0-9_]+|\s+|.', unicode: true);
  List<String> split(String s) =>
      token.allMatches(s).map((m) => m[0]!).toList();
  final a = split(suggestion), b = split(actual);
  if (a.length * b.length > 1500000) return [(text: actual, shared: false)];
  final grid = List.generate(a.length + 1, (_) => Uint16List(b.length + 1));
  for (int i = a.length - 1; i >= 0; i--) {
    for (int j = b.length - 1; j >= 0; j--) {
      final down = grid[i + 1][j], right = grid[i][j + 1];
      grid[i][j] = a[i] == b[j]
          ? 1 + grid[i + 1][j + 1]
          : (down > right ? down : right);
    }
  }
  int i = 0;
  final spans = <({String text, bool shared})>[];
  for (int j = 0; j < b.length; j++) {
    while (i < a.length && a[i] != b[j] && grid[i + 1][j] > grid[i][j + 1]) {
      i++;
    }
    final shared = i < a.length && a[i] == b[j];
    if (shared) i++;
    if (spans.isNotEmpty && spans.last.shared == shared) {
      spans.add((text: spans.removeLast().text + b[j], shared: shared));
    } else {
      spans.add((text: b[j], shared: shared));
    }
  }
  return spans;
}
