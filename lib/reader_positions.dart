part of 'main.dart';

/// Resolve a previously saved quote only when its range is already correct or
/// when the quote uniquely identifies a new location. Never guess between two
/// occurrences, and never delete the user's original data.
int? uniqueQuotePosition(String text, String quote, int previous) {
  if (quote.isEmpty) return null;
  if (previous >= 0 &&
      previous + quote.length <= text.length &&
      text.startsWith(quote, previous))
    return previous;
  final p = text.indexOf(quote);
  if (p < 0 || text.indexOf(quote, p + 1) >= 0) return null;
  return p;
}

void upgradeEpubAnchors(Book book, RowData data) {
  if (data['epubLayout'] == 2) return;
  final previousLength = (data['length'] as int?) ?? book.length;
  final previousPos = (data['pos'] as int?) ?? 0;
  final marks = data['marks'] as List? ?? [];
  // Keep only positional data, never a second copy of the book file.
  data['epubLegacy'] ??= <String, dynamic>{
    'length': previousLength,
    'pos': previousPos,
    'marks': [
      for (final mark in marks)
        Map<String, dynamic>.of(mark as Map<String, dynamic>),
    ],
  };
  final anchors = <(int, int)>[];
  for (final mark in marks) {
    final a = mark['a'] as int? ?? 0;
    final quote = mark['q'] as String? ?? '';
    final found = relocateAnnotation(book.text, mark);
    if (found == null) {
      mark['anchorPending'] = true;
    } else {
      anchors.add((a, found));
      mark['a'] = found;
      mark['b'] = found + quote.length;
      mark.remove('anchorPending');
    }
  }

  // Versions without a saved quote can provide only a nearby content
  // estimate. Anchor to a verified nearby highlight rather than a page number.
  var restored = previousPos;
  final q = data['posQuote'] as String? ?? '';
  final found = uniqueQuotePosition(book.text, q, previousPos);
  if (found != null) {
    restored = found;
  } else if (previousPos > 0 && anchors.isNotEmpty) {
    anchors.sort(
      (a, b) =>
          (a.$1 - previousPos).abs().compareTo((b.$1 - previousPos).abs()),
    );
    final nearest = anchors.first;
    restored += nearest.$2 - nearest.$1;
  } else if (previousPos > 0 &&
      book.length != previousLength &&
      previousLength > 0) {
    restored = (previousPos * book.length / previousLength).round();
  }
  data['pos'] = restored.clamp(0, book.length);
  data['length'] = book.length;
  data['epubLayout'] = 2;
}
