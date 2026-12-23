part of 'engine.dart';

/// Serialized normalized model. Never includes progress or user annotations.
/// Parser changes that affect model contents must also bump this version.
const epubSnapshotVersion = 2;
// TOC-only changes do not invalidate exact page geometry caches.
const epubLayoutModelRevision = 1;
const _snapshotMaxBytes = 72 * 1024 * 1024;

class EpubSnapshot {
  static List<dynamic> _target(BookTarget t, [int depth = 0]) {
    if (depth > 8) throw const FormatException('snapshot target depth');
    return [
      t.path,
      t.fragment,
      t.position,
      t.note,
      t.isFootnote,
      [
        for (final (label, target) in t.noteLinks)
          [label, _target(target, depth + 1)],
      ],
    ];
  }

  static List<dynamic> _link(BookLink l) => [
    l.start,
    l.end,
    l.href,
    l.target == null ? null : _target(l.target!),
  ];

  static int _mask(InlineRun r) =>
      (r.bold ? 1 : 0) |
      (r.italic ? 2 : 0) |
      (r.underline ? 4 : 0) |
      (r.code ? 8 : 0) |
      (r.subscript ? 16 : 0) |
      (r.superscript ? 32 : 0);

  static Uint8List encode(Book b) {
    if (b.pdf != 0 || b.blocks.any((x) => x.image != null)) {
      throw const FormatException('not a file-backed EPUB');
    }
    final out = utf8.encode(
      jsonEncode([
        epubSnapshotVersion,
        b.title,
        b.author,
        b.coverPath,
        b.length,
        [
          for (final k in b.blocks)
            [
              k.text,
              k.start,
              k.level,
              k.imagePath,
              k.role,
              k.indentEm,
              k.alignment,
              k.runs.isEmpty
                  ? null
                  : [
                      for (final r in k.runs)
                        [r.start, r.end, _mask(r), r.ruby],
                    ],
              k.links.isEmpty ? null : k.links.map(_link).toList(),
              k.anchors.isEmpty ? null : k.anchors,
            ],
        ],
        [
          for (final (start, label) in b.toc) [start, label],
        ],
        b.chapterStarts.toList(),
        b.links.map(_link).toList(),
        [for (final t in b.targets.values) _target(t)],
        [
          for (final entry in b.authoredNavigation)
            [
              entry.label,
              entry.depth,
              entry.offset,
              entry.href,
              entry.fragment,
            ],
        ],
      ]),
    );
    if (out.length > _snapshotMaxBytes)
      throw const FormatException('snapshot too large');
    return out;
  }

  static Book decode(Uint8List bytes) {
    if (bytes.length > _snapshotMaxBytes)
      throw const FormatException('snapshot too large');
    final raw = jsonDecode(utf8.decode(bytes)) as List;
    if (raw.length != 11 || raw[0] != epubSnapshotVersion)
      throw const FormatException('snapshot version');
    final int length = raw[4];
    final items = raw[5] as List;
    if (length < 1 ||
        length > decodedBookUnits ||
        items.isEmpty ||
        items.length > decodedBookBlocks) {
      throw const FormatException('snapshot dimensions');
    }
    int bounded(dynamic value, int min, int max) {
      if (value is! int || value < min || value > max)
        throw const FormatException('snapshot offset');
      return value;
    }

    BookTarget target(List t, [int depth = 0]) {
      if (depth > 8) throw const FormatException('snapshot target depth');
      return BookTarget(
        t[0],
        t[1],
        t[2] == null ? null : bounded(t[2], 0, length),
        note: t[3],
        isFootnote: t[4],
        noteLinks: [
          for (final n in t[5] as List)
            (n[0] as String, target(n[1], depth + 1)),
        ],
      );
    }

    BookLink link(List l, int max) {
      final first = bounded(l[0], 0, max - 1);
      return BookLink(
        first,
        bounded(l[1], first + 1, max),
        l[2],
        target: l[3] == null ? null : target(l[3]),
      );
    }

    final b = Book(raw[1])
      ..author = raw[2]
      ..coverPath = raw[3];
    var expectStart = 0;
    for (final v in items) {
      final String text = v[0];
      final len = text.length;
      if (len == 0 || v[1] != expectStart || len + expectStart > length) {
        throw const FormatException('snapshot blocks differ');
      }
      b.blocks.add(
        Block(
          text,
          expectStart,
          bounded(v[2], -2, 6),
          null,
          imagePath: v[3],
          role: v[4],
          indentEm: (v[5] as num?)?.toDouble(),
          alignment: v[6],
          runs: v[7] == null
              ? const []
              : [
                  for (final r in v[7] as List)
                    InlineRun(
                      bounded(r[0], 0, len - 1),
                      bounded(r[1], (r[0] as int) + 1, len),
                      bold: r[2] & 1 != 0,
                      italic: r[2] & 2 != 0,
                      underline: r[2] & 4 != 0,
                      code: r[2] & 8 != 0,
                      subscript: r[2] & 16 != 0,
                      superscript: r[2] & 32 != 0,
                      ruby: r[3],
                    ),
                ],
          links: v[8] == null
              ? const []
              : [for (final l in v[8] as List) link(l, len)],
          anchors: v[9] == null ? const {} : Map<String, int>.from(v[9] as Map),
        ),
      );
      expectStart += len + 1;
    }
    if (expectStart - 1 != length)
      throw const FormatException('snapshot text length');
    b.toc = [
      for (final v in raw[6] as List)
        (bounded(v[0], 0, length), v[1] as String),
    ];
    b.chapterStarts.addAll((raw[7] as List).map((v) => bounded(v, 0, length)));
    b.links.addAll((raw[8] as List).map((l) => link(l, length)));
    for (final v in raw[9] as List) {
      final t = target(v);
      b.targets[(t.path, t.fragment)] = t;
    }
    final navigation = raw[10] as List;
    if (navigation.length > maxChapterEntries) {
      throw const FormatException('snapshot navigation count');
    }
    b.authoredNavigation = [
      for (final row in navigation)
        ChapterEntry(
          row[0] as String,
          bounded(row[1], 0, maxChapterDepth),
          row[2] == null ? null : bounded(row[2], 0, length),
          href: row[3] as String?,
          fragment: row[4] as String?,
        ),
    ];
    return b.finish();
  }
}
