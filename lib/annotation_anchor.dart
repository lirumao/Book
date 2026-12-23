import 'dart:math' as math;

/// Unicode-safe slices keep stored context serializable even if a cut lands
/// between a surrogate pair. Offsets remain UTF-16 to match reader layout.
String anchorSlice(String text, int a, int b) {
  if (a > 0 && a < text.length && (text.codeUnitAt(a) & 0xfc00) == 0xdc00) a++;
  if (b > a && b < text.length && (text.codeUnitAt(b) & 0xfc00) == 0xdc00) b--;
  return text.substring(a, math.max(a, b));
}

Map<String, dynamic> annotationContext(String text, int a, int b) => {
  'left': anchorSlice(text, math.max(0, a - 24), a),
  'right': anchorSlice(text, b, math.min(text.length, b + 24)),
};

/// A current anchor must match original text and any saved flank context.
int? verifiedAnnotationOffset(String text, Map row) {
  final a = row['a'], b = row['b'], q = row['q'];
  if (row['anchorPending'] == true ||
      a is! int ||
      b is! int ||
      q is! String ||
      a < 0 ||
      b <= a ||
      b > text.length ||
      b - a != q.length)
    return null;
  return _matches(text, a, q, row) ? a : null;
}

bool _matches(String text, int a, String q, Map row) {
  if (!text.startsWith(q, a)) return false;
  final left = row['left'], right = row['right'];
  return (left is! String ||
          (a >= left.length && text.startsWith(left, a - left.length))) &&
      (right is! String || text.startsWith(right, a + q.length));
}

/// For a changed parser, a coincidental match at the former offset is
/// insufficient. Only exact text+context with a single match is relocatable.
/// Stops after two possible matches; never mutates the stored original.
int? relocateAnnotation(String text, Map row) {
  final q = row['q'];
  if (q is! String || q.isEmpty) return null;
  int? result;
  var start = 0;
  while (true) {
    final i = text.indexOf(q, start);
    if (i < 0) return result;
    if (_matches(text, i, q, row)) {
      if (result != null) return null;
      result = i;
    }
    start = i + 1;
  }
}
