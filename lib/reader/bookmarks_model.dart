part of '../main.dart';

/// Saves source identity and normalized content coordinates, never layout pages
/// for reflowable books. Context is verified before seeking; no fuzzy guess.
class ReaderBookmark {
  static int _edge(String text, int i) {
    if (i > 0 && i < text.length && (text.codeUnitAt(i) & 0xfc00) == 0xdc00) {
      return i - 1;
    }
    return i;
  }

  static RowData? capture(
    Book book,
    String identity,
    int offset,
    DateTime now, {
    String? requiredSection,
  }) {
    if (book.pdf > 0) {
      if (offset < 0 || offset >= book.pdf) return null;
      return {
        'source': identity,
        'kind': 'pdf',
        'offset': offset,
        'created': now.millisecondsSinceEpoch,
      };
    }
    final text = book.text;
    if (offset < 0 || offset >= text.length) return null;
    final start = _edge(text, offset);
    String? section;
    var sectionStart = -1;
    for (final pair in book.targets.entries) {
      final p = pair.value.position;
      if (pair.key.$2.isEmpty && p != null && p <= start && p > sectionStart) {
        section = pair.key.$1;
        sectionStart = p;
      }
    }
    if (requiredSection != null && section != requiredSection) return null;
    var nextSection = text.length;
    if (section != null) {
      for (final entry in book.targets.entries) {
        final p = entry.value.position;
        if (entry.key.$2.isEmpty && p != null && p > start && p < nextSection) {
          nextSection = p;
        }
      }
    }
    // The whole-book model inserts a newline between documents; the
    // standalone chapter ends at its last character.
    final sectionEnd =
        nextSection < text.length &&
            nextSection > start + 1 &&
            text.codeUnitAt(nextSection - 1) == 0x0a
        ? nextSection - 1
        : nextSection;
    final left = _edge(text, max(max(0, sectionStart), start - 36));
    final right = _edge(text, min(sectionEnd, start + 72));
    return {
      'source': identity,
      'kind': 'text',
      'offset': start,
      'before': text.substring(left, start),
      'after': text.substring(start, right),
      if (section != null) 'section': section,
      if (section != null) 'local': start - sectionStart,
      if (requiredSection != null) 'sectionOffsetOnly': true,
      'created': now.millisecondsSinceEpoch,
    };
  }

  static int? resolve(Book book, String identity, Map item) {
    if (item['source'] != identity || item['offset'] is! int) return null;
    final pos = item['offset'] as int;
    if (item['kind'] == 'pdf') {
      return pos >= 0 && pos < book.pdf ? pos : null;
    }
    if (item['kind'] != 'text' || book.pdf > 0) return null;
    final before = item['before'], after = item['after'];
    if (before is! String ||
        after is! String ||
        after.isEmpty ||
        before.length > 37 ||
        after.length > 72)
      return null;
    bool verified(int at) =>
        at >= before.length &&
        at + after.length <= book.text.length &&
        book.text.startsWith(before, at - before.length) &&
        book.text.startsWith(after, at);
    final section = item['section'];
    if (section != null) {
      final local = item['local'];
      if (section is! String || local is! int || local < 0) return null;
      final start = book.targets[(section, '')]?.position;
      if (start == null) return null;
      var end = book.text.length;
      for (final entry in book.targets.entries) {
        final p = entry.value.position;
        if (entry.key.$2.isEmpty && p != null && p > start && p < end) end = p;
      }
      final at = start + local;
      return at < end && verified(at) ? at : null;
    }
    return verified(pos) ? pos : null;
  }

  static List<dynamic> insert(List<dynamic> rows, RowData mark) {
    for (final row in rows.whereType<Map>()) {
      if (row['source'] != mark['source'] || row['kind'] != mark['kind']) {
        continue;
      }
      if (mark['section'] is String &&
          row['section'] == mark['section'] &&
          mark['local'] is int &&
          row['local'] == mark['local']) {
        // A cold preview has no whole-book offset but this content-addressed
        // chapter locator is identical to the one from the canonical reader.
        return rows;
      }
      if (row['offset'] == mark['offset'] &&
          row['section'] == mark['section'] &&
          row['local'] == mark['local'] &&
          row['after'] == mark['after'] &&
          row['before'] == mark['before']) {
        return rows;
      }
    }
    return [...rows, mark];
  }

  static List<dynamic> remove(List<dynamic> rows, Set<Object> selected) =>
      rows.where((row) => !selected.contains(row)).toList();

  static List<dynamic> rows(RowData record) {
    final stored = record['bookmarks'];
    return stored is List ? stored : const [];
  }
}

/// Uses a single nonlinear curve for ribbon travel; no continuous buzzing.
/// Crossing the commit point is announced once by the device haptic engine.
class BookmarkPullCurve {
  static const activation = 12.0;
  static const threshold = 48.0;
  static const retreat = 24.0;
  static double displacement(double input) =>
      (64 * (1 - exp(-max(0, input) / 92))).toDouble();
}

/// Competes with the scroll view only when the second finger lands before
