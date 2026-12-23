import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:math';

import 'package:xml/xml.dart';
import 'package:characters/characters.dart';
import 'package:html/dom.dart' as html;
import 'package:html/parser.dart' as html_parser;

part 'epub/epub_files.dart';
part 'epub/epub_document_parser.dart';
part 'epub/epub_flow_style.dart';
part 'epub/epub_flow_parser.dart';
part 'epub_snapshot.dart';
part 'navigation_index.dart';

typedef RowData = Map<String, dynamic>;

class InlineRun {
  const InlineRun(
    this.start,
    this.end, {
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.code = false,
    this.subscript = false,
    this.superscript = false,
    this.ruby,
  });
  final int start, end;
  final bool bold, italic, underline, code, subscript, superscript;
  final String? ruby;
}

class BookTarget {
  const BookTarget(
    this.path,
    this.fragment,
    this.position, {
    this.note,
    this.isFootnote = false,
    this.noteLinks = const [],
  });
  final String path, fragment;
  final int? position;
  final String? note;
  final bool isFootnote;
  final List<(String, BookTarget)> noteLinks;
}

class BookLink {
  BookLink(this.start, this.end, this.href, {this.target});
  final int start, end;
  final String href;
  BookTarget? target;
}

class Block {
  final String text;
  final int start, level;
  final Uint8List? image;
  final String? imagePath;
  final String role;
  final double? indentEm;
  final String? alignment;
  final List<InlineRun> runs;
  final List<BookLink> links;
  final Map<String, int> anchors;

  Block(
    this.text,
    this.start,
    this.level,
    this.image, {
    this.role = 'p',
    this.imagePath,
    this.indentEm,
    this.alignment,
    this.runs = const [],
    this.links = const [],
    this.anchors = const {},
  });

  bool get prose =>
      image == null && imagePath == null && level == 0 && role == 'p';
  bool get paragraph => prose;

  Block withHeading(int rank, {String role = 'heading'}) => Block(
    text,
    start,
    rank,
    image,
    role: role,
    imagePath: imagePath,
    indentEm: indentEm,
    alignment: alignment,
    runs: runs,
    links: links,
    anchors: anchors,
  );

  // Match short all-caps pinyin placed directly beneath a Chinese title,
  // such as 万历皇帝 / WAN LI HUANG DI. Do not match prose or an English title.
  static final _shortHanTitle = RegExp(r'^[\u3400-\u9fff]{2,16}$');
  static final _romanTitle = RegExp(
    r'^[A-ZÜĀĒĪŌŪǕÁÉÍÓÚǗǍĚǏǑǓǙÀÈÌÒÙǛ]+(?:[ \t]+[A-ZÜĀĒĪŌŪǕÁÉÍÓÚǗǍĚǏǑǓǙÀÈÌÒÙǛ]+){1,15}$',
  );
  static bool looksLikeRomanSubtitle(String title, String subtitle) {
    final han = title.trim(), roman = subtitle.trim();
    return _shortHanTitle.hasMatch(han) &&
        roman.length <= 100 &&
        _romanTitle.hasMatch(roman) &&
        roman.split(RegExp(r'[ \t]+')).length == han.length;
  }

  int? get romanSubtitleOffset {
    if (level <= 0) return null;
    final newline = text.indexOf('\n');
    if (newline < 0 ||
        !looksLikeRomanSubtitle(
          text.substring(0, newline),
          text.substring(newline + 1),
        )) {
      return null;
    }
    return newline + 1;
  }
}

// A book's compressed file size is independent of its decoded text.
const decodedBookUnits = 32000000;
const decodedBookBlocks = 400000;

class Book {
  String title, author = '';
  Uint8List? cover;
  String? coverPath;
  List<Block> blocks = [];
  List<(int, String)> toc = [];
  List<ChapterEntry> authoredNavigation = const [];
  late final NavigationIndex navigation = NavigationIndex(
    authoredNavigation.isNotEmpty
        ? authoredNavigation
        : [for (final (offset, label) in toc) ChapterEntry(label, 0, offset)],
  );
  final chapterStarts = <int>{};
  late final sortedChapterStarts = List<int>.of(chapterStarts)..sort();
  final links = <BookLink>[];
  final targets = <(String, String), BookTarget>{};
  String text = '';
  int length = 0, pdf = 0;
  Book(this.title);
  void add(String val, [int level = 0, Uint8List? image]) =>
      addBlock(val.trim(), level: level, image: image);

  /// The source parser supplies normalized text and matching UTF-16 metadata.
  bool addBlock(
    String s, {
    int level = 0,
    Uint8List? image,
    String? imagePath,
    String role = 'p',
    double? indentEm,
    String? alignment,
    List<InlineRun> runs = const [],
    List<BookLink> links = const [],
    Map<String, int> anchors = const {},
  }) {
    if (s.trim().isEmpty) return false;
    if (length + s.length > decodedBookUnits) {
      throw const FormatException('解码后的正文超过 3200 万个字符单位；请将超长正文分卷');
    }
    if (blocks.length >= decodedBookBlocks) {
      throw const FormatException('正文段落超过 40 万段；请将超长正文分卷');
    }
    if (level > 0) {
      toc.add((length, s));
      if (level == 1 || _chapterHeading.hasMatch(s.trim()))
        chapterStarts.add(length);
    }
    blocks.add(
      Block(
        s,
        length,
        level,
        image,
        role: role,
        indentEm: indentEm,
        alignment: alignment,
        runs: runs,
        links: links,
        anchors: anchors,
        imagePath: imagePath,
      ),
    );
    length += s.length + 1;
    return true;
  }

  Book finish() {
    if (blocks.isEmpty) throw const FormatException('未找到可读正文');
    text = blocks.map((b) => b.text).join('\n');
    length = text.length;
    // Build the index in the same worker that normalizes the book. Opening a
    // directory only projects visible branches and performs a binary lookup.
    if (toc.isNotEmpty || authoredNavigation.isNotEmpty) {
      navigation.entries.length;
    }
    return this;
  }

  int pageAt(List<int> starts, int pos) {
    if (starts is IdentityIntList) {
      if (starts.isEmpty || pos <= 0) return 0;
      return pos >= starts.length ? starts.length - 1 : pos;
    }
    int a = 0, b = starts.length;
    while (a < b) {
      int mid = (a + b) ~/ 2;
      if (starts[mid] <= pos) {
        a = mid + 1;
      } else {
        b = mid;
      }
    }
    return max(0, a - 1);
  }
}

/// Read-only O(1) sequence [0, 1, ..., length - 1] used for fixed-index PDF pages.
class IdentityIntList extends ListBase<int> {
  IdentityIntList(this._length);
  final int _length;
  @override
  int get length => _length;
  @override
  set length(int value) => throw UnsupportedError('fixed page sequence');
  @override
  int operator [](int index) {
    RangeError.checkValidIndex(index, this);
    return index;
  }

  @override
  void operator []=(int index, int value) =>
      throw UnsupportedError('fixed page sequence');
}

final _chapterHeading = RegExp(
  r'^(?:第[〇零一二三四五六七八九十百千两兩壹贰叁肆伍陆柒捌玖拾0-9０-９]{1,12}[卷章节回部節開]|chapter\s+[0-9ivxlcdm]+\b|序言|前言|後記|后记)',
  caseSensitive: false,
);

const txtEncodings = [
  'utf-8',
  'utf-16le',
  'utf-16be',
  'gb18030',
  'gbk',
  'big5',
];

Book plain(String title, String text) {
  final b = Book(title);
  for (final line in const LineSplitter().convert(text)) {
    addPlainLine(b, line);
  }
  return b.finish();
}

void addPlainLine(Book book, String line) => book.add(
  line,
  _chapterHeading.hasMatch(line.trimLeft()) && line.length < 85 ? 1 : 0,
);

/// Optional diagnostics for comparing equivalent inputs in host benchmarks.
class EpubReadMetrics {
  int htmlParses = 0;
}

Book epub(
  String name,
  Map<String, Uint8List> data, {
  EpubReadMetrics? metrics,
  bool firstLinearOnly = false,
  String? sectionPath,
}) => _EpubDocument(
  name,
  _EpubFiles.memory(data),
  metrics: metrics,
  firstLinearOnly: firstLinearOnly,
  sectionPath: sectionPath,
).read();

/// Scratch holds numbered files materialized by Android after streaming ZIP
/// validation. Virtual EPUB paths are never used as filesystem paths.
Book epubFromFiles(
  String name,
  String folder,
  Map<String, int> entries, {
  bool firstLinearOnly = false,
  String? sectionPath,
}) => _EpubDocument(
  name,
  _EpubFiles.disk(folder, entries),
  firstLinearOnly: firstLinearOnly,
  sectionPath: sectionPath,
).read();

String dateKey(DateTime d) => d.toIso8601String().substring(0, 10);
int coverage(Iterable rows, {int? limit}) {
  // Buckets split by time keep their visit identifier. A five second visit
  // across midnight still qualifies; multiple visits are merged by source range.
  final visits = <(Object?, String, int, int), int>{};
  final ranges = <(int, int)>[];
  for (final r in rows) {
    final a = r['a'] as int, b = r['b'] as int, ms = r['ms'] as int;
    final visit = r['visit'];
    if (visit is String) {
      final k = (r['id'], visit, a, b);
      visits[k] = (visits[k] ?? 0) + ms;
    } else if (ms >= 5000) {
      ranges.add((a, b));
    }
  }
  for (final e in visits.entries) {
    if (e.value >= 5000) ranges.add((e.key.$3, e.key.$4));
  }
  ranges.sort((x, y) => x.$1.compareTo(y.$1));
  var n = 0, last = 0;
  for (final (a, b) in ranges) {
    final end = limit == null ? b : min(b, limit);
    n += max(0, end - max(last, a));
    last = max(last, end);
  }
  return n;
}

(int, int) cluster(String s, int pos) {
  int p = 0;
  for (final c in s.characters) {
    if (p + c.length > pos) return (p, p + c.length);
    p += c.length;
  }
  return (p, p);
}

/// A rendered page has a two-minute observation window, renewed only by
/// interaction. Monotonic elapsed time is the duration source; civil time
/// labels the resulting intervals but never adds or subtracts duration.
class Session {
  final List events;
  final String id;
  final int a, b;
  int elapsed = 0, activeUntil = 120000;
  final DateTime start;
  final String key;
  final DateTime Function(int)? localTime;
  Session(
    this.events,
    this.id,
    this.a,
    this.b,
    this.start,
    this.key, {
    this.localTime,
  });

  DateTime _at(int elapsed) {
    final epoch = start.millisecondsSinceEpoch + elapsed;
    return localTime?.call(epoch) ??
        DateTime.fromMillisecondsSinceEpoch(epoch, isUtc: start.isUtc);
  }

  (String, int, int) _bucket(DateTime t) =>
      (dateKey(t), t.hour, t.timeZoneOffset.inMilliseconds);

  void pulse(int ms, {bool interaction = false}) {
    if (ms < elapsed) return;
    final stop = min(ms, activeUntil);
    if (interaction) activeUntil = ms + 120000;
    if (stop < 5000) return;
    var p = elapsed;
    while (p < stop) {
      final time = _at(p), bucket = _bucket(time);
      // The qualifying interval is at most two minutes between interaction
      // pulses. A civil hour/offset boundary can occur before the nominal next
      // hour, including backward and half-hour DST changes. Search elapsed
      // time rather than constructing a potentially ambiguous local hour.
      var end = stop;
      if (_bucket(_at(stop - 1)) != bucket) {
        var low = p + 1, high = stop;
        while (low < high) {
          final mid = low + (high - low) ~/ 2;
          if (_bucket(_at(mid)) == bucket) {
            low = mid + 1;
          } else {
            high = mid;
          }
        }
        end = low;
      }
      final segment =
          '$key-${start.millisecondsSinceEpoch}-${bucket.$1}-${bucket.$2}-${bucket.$3}';
      final timeMs = time.millisecondsSinceEpoch;
      final last = events.isNotEmpty ? events.last : null;
      if (last is Map &&
          last['segment'] == segment &&
          (last['t'] as int) + (last['ms'] as int) == timeMs) {
        events.last['ms'] += end - p;
      } else {
        events.add({
          'k': '$segment-$p',
          'segment': segment,
          'visit': key,
          'id': id,
          'a': a,
          'b': b,
          't': timeMs,
          'tzOffsetMs': bucket.$3,
          'day': bucket.$1,
          'hour': bucket.$2,
          'ms': end - p,
        });
      }
      p = end;
    }
    // Consume the inactive gap, too. A late interaction starts a new active
    // window at that interaction, never reattributes the gap.
    elapsed = ms;
  }
}

RowData validateArchive(dynamic value) {
  void check(bool pass) {
    if (!pass) throw const FormatException('阅读档案损坏或版本不兼容');
  }

  bool integer(dynamic v, int a, int b) => v is int && v >= a && v <= b;
  bool date(dynamic v) =>
      v is String &&
      v.length == 10 &&
      DateTime.tryParse(v) != null &&
      dateKey(DateTime.parse(v)) == v;
  check(
    value is RowData &&
        value['version'] == 1 &&
        value['books'] is RowData &&
        value['settings'] is RowData &&
        value['events'] is List,
  );
  final RowData books = value['books'], s = value['settings'];
  final maximumHistory = <String, int>{};
  for (var e in books.entries) {
    final m = e.value;
    check(
      RegExp(r'^[0-9a-f]{64}$').hasMatch(e.key) &&
          m is RowData &&
          m['title'] is String &&
          m['author'] is String &&
          m['group'] is String &&
          m['recent'] is int &&
          ['txt', 'epub', 'pdf'].contains(m['type']) &&
          integer(m['length'], 1, decodedBookUnits + 1) &&
          integer(m['pos'], 0, m['length']) &&
          m['marks'] is List,
    );
    check(
      m['txtEncoding'] == null ||
          (m['type'] == 'txt' && txtEncodings.contains(m['txtEncoding'])),
    );
    if (m['epubIndexPending'] != null) {
      check(
        m['epubIndexPending'] == true &&
            m['type'] == 'epub' &&
            m['pos'] == 0 &&
            (m['marks'] as List).isEmpty,
      );
    }
    final history = m['epubLegacy'];
    if (history != null) {
      check(
        m['type'] == 'epub' &&
            history is RowData &&
            integer(history['length'], 1, decodedBookUnits + 1) &&
            integer(history['pos'], 0, history['length']) &&
            history['marks'] is List,
      );
    }
    maximumHistory[e.key] = history == null || history['length'] < m['length']
        ? m['length']
        : history['length'];
    check(
      m['posQuote'] == null ||
          (m['posQuote'] is String && m['posQuote'].length <= 56),
    );
    if (m['furthest'] != null) {
      check(integer(m['furthest'], 0, maximumHistory[e.key]!));
    }
    final bookmarks = m['bookmarks'];
    if (bookmarks != null) {
      check(bookmarks is List && bookmarks.length <= 10000);
      final keys = <(String, int, String?, int?, String?, String?)>{};
      for (final mark in bookmarks as List) {
        check(mark is RowData);
        final row = mark as RowData;
        final pdf = row['kind'] == 'pdf';
        final kind = row['kind'], at = row['offset'];
        final section = row['section'], local = row['local'];
        final before = row['before'], after = row['after'];
        check(
          row['source'] == e.key &&
              (pdf
                  ? m['type'] == 'pdf'
                  : kind == 'text' && m['type'] != 'pdf') &&
              integer(row['created'], 0, 253402300799999) &&
              integer(
                at,
                0,
                pdf ? (m['length'] as int) - 1 : decodedBookUnits,
              ) &&
              (pdf
                  ? before == null &&
                        after == null &&
                        section == null &&
                        local == null
                  : before is String &&
                        before.length <= 37 &&
                        after is String &&
                        after.isNotEmpty &&
                        after.length <= 72 &&
                        ((section == null && local == null) ||
                            (m['type'] == 'epub' &&
                                section is String &&
                                section.isNotEmpty &&
                                section.length <= 2048 &&
                                integer(local, 0, decodedBookUnits)))),
        );
        check(
          keys.add((
            kind as String,
            at as int,
            section as String?,
            local as int?,
            before as String?,
            after as String?,
          )),
        );
      }
    }
    check(m['done'] == null || date(m['done']));
    check(m['turns'] == null || m['turns'] is int);
    if (m['finishes'] != null)
      check(m['finishes'] is List && (m['finishes'] as List).every(date));
    for (final r in m['marks']) {
      final maxRange = r is RowData && r['anchorPending'] == true
          ? maximumHistory[e.key]!
          : m['length'];
      check(
        r is RowData &&
            integer(r['color'], 0, 5) &&
            r['note'] is String &&
            r['q'] is String &&
            date(r['day']) &&
            integer(r['a'], 0, maxRange) &&
            integer(r['b'], r['a'] + 1, maxRange) &&
            r['q'].length == r['b'] - r['a'] &&
            (r['left'] == null ||
                (r['left'] is String && r['left'].length <= 24)) &&
            (r['right'] == null ||
                (r['right'] is String && r['right'].length <= 24)) &&
            (r['created'] == null ||
                integer(r['created'], 0, 253402300799999)) &&
            (r['modified'] == null ||
                integer(r['modified'], 0, 253402300799999)),
      );
    }
  }
  final keys = <String>{};
  for (final r in value['events']) {
    check(
      r is RowData &&
          books.containsKey(r['id']) &&
          r['k'] is String &&
          keys.add(r['k']) &&
          date(r['day']) &&
          integer(r['hour'], 0, 23) &&
          integer(r['ms'], 1, 7200000) &&
          integer(r['t'], 0, 253402300799999) &&
          (r['tzOffsetMs'] == null ||
              integer(r['tzOffsetMs'], -86400000, 86400000)) &&
          (r['visit'] == null ||
              (r['visit'] is String && r['visit'].length <= 160)) &&
          integer(r['a'], 0, maximumHistory[r['id']]!) &&
          integer(r['b'], r['a'], maximumHistory[r['id']]!),
    );
  }
  for (final e in {
    'size': (13, 32),
    'height': (1.25, 2.2),
    'word': (0, 10),
    'letter': (0, 4),
    'margin': (14, 46),
  }.entries) {
    final v = s[e.key];
    if (v != null) check(v is num && v >= e.value.$1 && v <= e.value.$2);
  }
  for (final e in {
    'mode': 2,
    'paper': 5,
    'sort': 2,
    'annual': 9999,
    'daily': 9999,
  }.entries) {
    if (s[e.key] != null) check(integer(s[e.key], 0, e.value));
  }
  check(s['appearance'] == null || ['light', 'dark'].contains(s['appearance']));
  check(s['indent'] == null || integer(s['indent'], -1, 4));
  return value;
}
