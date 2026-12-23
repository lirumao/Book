part of 'engine.dart';

/// Publisher navigation is deliberately separate from pagination and from the
/// legacy heading table. The same target may have more than one display row.
class ChapterEntry {
  const ChapterEntry(
    this.label,
    this.depth,
    this.offset, {
    this.href,
    this.fragment,
  });
  final String label;
  final int depth;
  final int? offset;
  final String? href, fragment;
}

const maxChapterEntries = 30000;
const maxChapterDepth = 48;

class NavigationIndex {
  NavigationIndex(List<ChapterEntry> input)
    : entries = List.unmodifiable(input),
      parents = List.filled(input.length, -1),
      subtreeEnd = List.filled(input.length, input.length) {
    final stack = <int>[];
    final offsetOrder = <int>[];
    for (var i = 0; i < entries.length; i++) {
      while (stack.isNotEmpty &&
          entries[stack.last].depth >= entries[i].depth) {
        subtreeEnd[stack.removeLast()] = i;
      }
      if (stack.isNotEmpty) parents[i] = stack.last;
      stack.add(i);
      if (entries[i].offset != null) offsetOrder.add(i);
    }
    offsetOrder.sort((a, b) {
      final byOffset = entries[a].offset!.compareTo(entries[b].offset!);
      if (byOffset != 0) return byOffset;
      final byDepth = entries[a].depth.compareTo(entries[b].depth);
      return byDepth != 0 ? byDepth : a.compareTo(b);
    });
    _offsetOrder = List.unmodifiable(offsetOrder);
  }

  final List<ChapterEntry> entries;
  final List<int> parents, subtreeEnd;
  late final List<int> _offsetOrder;

  bool hasChildren(int i) => subtreeEnd[i] > i + 1;
  Iterable<int> ancestorsOf(int i) sync* {
    while (i >= 0 && parents[i] >= 0) {
      i = parents[i];
      yield i;
    }
  }

  int current(int offset) {
    var l = 0, r = _offsetOrder.length;
    while (l < r) {
      final mid = (l + r) ~/ 2;
      if (entries[_offsetOrder[mid]].offset! <= offset) {
        l = mid + 1;
      } else {
        r = mid;
      }
    }
    return l == 0 ? -1 : _offsetOrder[l - 1];
  }

  List<int> rows(Set<int> expanded) {
    final result = <int>[];
    for (var i = 0; i < entries.length;) {
      result.add(i);
      i = expanded.contains(i) ? i + 1 : subtreeEnd[i];
    }
    return result;
  }
}
