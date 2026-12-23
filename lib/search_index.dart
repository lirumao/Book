import 'dart:math';
import 'dart:typed_data';

/// Persistent, lossy bigram postings per fixed UTF-16 text segment.
/// A missing bit proves no match can start in that segment. A set bit
/// merely selects a candidate; the original text must be checked.
class HanSearchIndex {
  static const segmentUnits = 4096;
  static const segmentBytes = 2048;
  static const _version = 1;
  static const _header = 12;
  static const maxBytes = 17 * 1024 * 1024;
  final Uint8List bytes;

  HanSearchIndex._(this.bytes);

  static bool _han(int unit) => unit >= 0x3400 && unit <= 0x9fff;
  static bool supports(String query) =>
      query.length >= 2 &&
      query.length <= segmentUnits &&
      query.codeUnits.every(_han);

  static int _size(int units) =>
      _header + ((units + segmentUnits - 1) ~/ segmentUnits) * segmentBytes;

  static int _hash(int a, int b) =>
      ((a * 40503) ^ (b * 19417) ^ (a << 7) ^ (b >> 3)) &
      (segmentBytes * 8 - 1);

  static HanSearchIndex? build(String text) {
    final length = _size(text.length);
    if (length > maxBytes) return null;
    final bytes = Uint8List(length);
    ByteData.sublistView(bytes)
      ..setUint32(0, _version)
      ..setUint32(4, text.length)
      ..setUint32(8, segmentUnits);
    if (text.length < 2) return HanSearchIndex._(bytes);
    var previous = text.codeUnitAt(0);
    for (var i = 1; i < text.length; i++) {
      final next = text.codeUnitAt(i);
      if (_han(previous) && _han(next)) {
        final hash = _hash(previous, next);
        final at =
            _header + ((i - 1) ~/ segmentUnits) * segmentBytes + (hash >> 3);
        bytes[at] |= 1 << (hash & 7);
      }
      previous = next;
    }
    return HanSearchIndex._(bytes);
  }

  static HanSearchIndex? decode(Uint8List? bytes, int textLength) {
    if (bytes == null ||
        bytes.length < _header ||
        bytes.length > maxBytes ||
        bytes.length != _size(textLength))
      return null;
    final header = ByteData.sublistView(bytes);
    if (header.getUint32(0) != _version ||
        header.getUint32(4) != textLength ||
        header.getUint32(8) != segmentUnits)
      return null;
    return HanSearchIndex._(bytes);
  }

  /// Offsets and non-overlapping matching agree with literal RegExp for
  /// supported Han-only queries, including a match crossing a segment edge.
  Iterable<int> matches(String text, String query, {int limit = 200}) sync* {
    if (!supports(query)) throw ArgumentError.value(query, 'query');
    if (limit <= 0) return;
    final hash = _hash(query.codeUnitAt(0), query.codeUnitAt(1));
    var emitted = 0, consumed = 0;
    final segments = (text.length + segmentUnits - 1) ~/ segmentUnits;
    for (var i = 0; i < segments; i++) {
      final at = _header + i * segmentBytes + (hash >> 3);
      if ((bytes[at] & (1 << (hash & 7))) == 0) continue;
      final start = i * segmentUnits;
      final end = min(text.length, start + segmentUnits);
      final slice = text.substring(
        start,
        min(text.length, end + query.length - 1),
      );
      var found = slice.indexOf(query, max(0, consumed - start));
      while (found >= 0 && start + found < end) {
        yield start + found;
        if (++emitted >= limit) return;
        consumed = start + found + query.length;
        if (consumed - start >= slice.length) break;
        found = slice.indexOf(query, consumed - start);
      }
    }
  }
}
