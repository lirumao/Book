import 'annotation_anchor.dart';

// Preserve annotation paint order even when ranges overlap.
class AnnotationIndex {
  AnnotationIndex(List rows) {
    for (var ordinal = 0; ordinal < rows.length; ordinal++) {
      final row = rows[ordinal];
      if (row is! Map || row['anchorPending'] == true) continue;
      final a = row['a'], b = row['b'], quote = row['q'], color = row['color'];
      if (a is int &&
          b is int &&
          a >= 0 &&
          b > a &&
          quote is String &&
          quote.length == b - a &&
          color is int) {
        _items.add((a, b, ordinal, row));
      }
    }
    _items.sort((a, b) => a.$1.compareTo(b.$1));
    while (_base < _items.length) {
      _base *= 2;
    }
    _ends = List.filled(_base * 2, -1);
    for (var i = 0; i < _items.length; i++) {
      _ends[_base + i] = _items[i].$2;
    }
    for (var i = _base - 1; i > 0; i--) {
      final a = _ends[i * 2], b = _ends[i * 2 + 1];
      _ends[i] = a > b ? a : b;
    }
  }

  final _items = <(int, int, int, Map)>[];
  int _base = 1;
  late final List<int> _ends;

  List<Map> overlap(int start, int end, String text) {
    if (start >= end) return const [];
    final result = <(int, int, int, Map)>[];
    void visit(int node, int a, int b) {
      if (a >= _items.length || _ends[node] <= start || _items[a].$1 >= end) {
        return;
      }
      if (b - a == 1) {
        final row = _items[a];
        if (verifiedAnnotationOffset(text, row.$4) != null) {
          result.add(row);
        }
        return;
      }
      final mid = (a + b) ~/ 2;
      visit(2 * node, a, mid);
      visit(2 * node + 1, mid, b);
    }

    visit(1, 0, _base);
    result.sort((a, b) => a.$3.compareTo(b.$3));
    return [for (final row in result) row.$4];
  }
}
