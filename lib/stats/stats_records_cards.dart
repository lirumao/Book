part of '../main.dart';

const _favoritesCanvas = CupertinoDynamicColor.withBrightness(
  color: Color(0xfff2f3f5),
  darkColor: bookDarkSurface,
);
typedef _CollectionCounts = ({int bookmark, int highlight, int note});

String _collectionTitle(Map book) =>
    book['title'] is String ? book['title'] as String : '未命名图书';
String _collectionAuthor(Map book) =>
    book['author'] is String ? (book['author'] as String).trim() : '';

Iterable<RowData> _collectionRows(Map book, String field) {
  final raw = book[field];
  return raw is List ? raw.whereType<RowData>() : const <RowData>[];
}

_RecordKind _markKind(RowData row) =>
    annotationHasNote(row) ? _RecordKind.note : _RecordKind.highlight;

_CollectionCounts _collectionCounts(Map book) {
  var notes = 0, highlights = 0;
  for (final row in _collectionRows(book, 'marks')) {
    if (_markKind(row) == _RecordKind.note) {
      notes++;
    } else {
      highlights++;
    }
  }
  return (
    bookmark: _collectionRows(book, 'bookmarks').length,
    highlight: highlights,
    note: notes,
  );
}

int _collectionTotal(_CollectionCounts counts) =>
    counts.bookmark + counts.highlight + counts.note;

List<String> _collectionCountLabels(_CollectionCounts counts) => [
  if (counts.bookmark != 0) '${counts.bookmark} 个书签',
  if (counts.highlight != 0) '${counts.highlight} 条高亮',
  if (counts.note != 0) '${counts.note} 个笔记',
];

class _SavedRecord {
  const _SavedRecord(this.kind, this.row, this.ordinal);
  final _RecordKind kind;
  final RowData row;
  final int ordinal;

  int get offset {
    final value = row[kind == _RecordKind.bookmark ? 'offset' : 'a'];
    return value is int ? value : -1;
  }

  bool get hasAnchor => row['anchorPending'] != true && offset >= 0;
  bool get pdf => kind == _RecordKind.bookmark && row['kind'] == 'pdf';
  LeafGlyph? get glyph => switch (kind) {
    _RecordKind.bookmark => LeafGlyph.bookmark,
    _RecordKind.highlight =>
      colorIndex == 5 ? LeafGlyph.underline : LeafGlyph.highlight,
    _RecordKind.note => null,
  };

  String get date {
    if (kind != _RecordKind.bookmark) {
      final value = row['day'];
      return value is String ? value : '';
    }
    final value = row['created'];
    return value is int && value >= 0 && value <= 253402300799999
        ? dateKey(DateTime.fromMillisecondsSinceEpoch(value))
        : '';
  }

  String get source {
    final value = row[kind == _RecordKind.bookmark ? 'after' : 'q'];
    return value is String ? value : '';
  }

  String get note {
    final value = row['note'];
    return kind == _RecordKind.note && value is String ? value : '';
  }

  int? get colorIndex {
    if (kind == _RecordKind.bookmark) return null;
    final value = row['color'];
    return (value is num ? value.round() : 0).clamp(0, 5);
  }
}

List<_SavedRecord> _collectRecords(String id, Map book) {
  final result = <({int? position, _SavedRecord saved})>[];
  void add(_RecordKind kind, RowData row) {
    final saved = _SavedRecord(kind, row, result.length);
    int? position = saved.hasAnchor ? saved.offset : null;
    if (position != null &&
        kind == _RecordKind.bookmark &&
        row['sectionOffsetOnly'] == true) {
      // A cold EPUB preview stores a chapter-local offset. Only compare it
      // to global offsets when the canonical book is already in memory and
      // the existing resolver can verify the original text.
      final canonical = _opened[id];
      position = canonical == null
          ? null
          : ReaderBookmark.resolve(canonical, id, row);
    }
    result.add((position: position, saved: saved));
  }

  for (final bookmark in _collectionRows(book, 'bookmarks')) {
    add(_RecordKind.bookmark, bookmark);
  }
  for (final mark in _collectionRows(book, 'marks')) {
    add(_markKind(mark), mark);
  }
  // When tied or missing, keep source order. This projection never changes
  // saved records nor pulls a book into memory just to sort the list.
  result.sort((a, b) {
    final left = a.position, right = b.position;
    if (left != null && right != null) {
      final cmp = left.compareTo(right);
      if (cmp != 0) return cmp;
    } else if (left != null || right != null) {
      return left != null ? -1 : 1;
    }
    return a.saved.ordinal.compareTo(b.saved.ordinal);
  });
  return [for (final entry in result) entry.saved];
}

class _CollectionBook {
  const _CollectionBook(this.id, this.data, this.counts);
  final String id;
  final Map data;
  final _CollectionCounts counts;

  String get title => _collectionTitle(data);
  String get author => _collectionAuthor(data);
  int get total => _collectionTotal(counts);
}

class _CollectionCover extends StatelessWidget {
  const _CollectionCover(this.id, this.book, {super.key});
  final String id;
  final Map book;

  @override
  Widget build(BuildContext context) {
    final canShowCover =
        book['title'] is String &&
        (book['author'] == null || book['author'] is String);
    return SizedBox(
      width: 62,
      child: ExcludeSemantics(
        child: canShowCover
            ? cover(id, hero: false)
            : AspectRatio(
                aspectRatio: 2 / 3,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    color: _favoritesCanvas.resolveFrom(context),
                  ),
                  child: Icon(
                    CupertinoIcons.book,
                    size: 21,
                    color: LeafColors.muted.resolveFrom(context),
                  ),
                ),
              ),
      ),
    );
  }
}

class _CollectionCountLine extends StatelessWidget {
  const _CollectionCountLine(this.counts, {super.key, this.fontSize = 13});

  final _CollectionCounts counts;
  final double fontSize;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 3,
    children: [
      for (final value in _collectionCountLabels(counts))
        Text(
          value,
          style: TextStyle(
            fontSize: fontSize,
            height: 1.4,
            color: LeafColors.muted.resolveFrom(context),
            fontFeatures: LeafTypography.numbers,
          ),
        ),
    ],
  );
}

class _CollectionBookCard extends StatelessWidget {
  const _CollectionBookCard(this.book, this.code, this.onPressed);

  final _CollectionBook book;
  final String? code;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final ink = LeafColors.foreground.resolveFrom(context);
    final muted = LeafColors.muted.resolveFrom(context);

    final byline = [
      if (book.author.isNotEmpty) book.author,
      if (code != null) code!,
    ].join(' · ');

    return CupertinoButton(
      key: ValueKey('favorites-book-${book.id}'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      pressedOpacity: LeafMotion.pressOpacity,
      onPressed: onPressed,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _CollectionCover(
            book.id,
            book.data,
            key: ValueKey('favorites-cover-${book.id}'),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  book.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink,
                    fontSize: 17,
                    fontWeight: FontWeight.w500,
                    height: 1.35,
                  ),
                ),
                if (byline.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    byline,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: muted, fontSize: 13, height: 1.4),
                  ),
                ],
                const SizedBox(height: 6),
                _CollectionCountLine(book.counts, fontSize: 12),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CollectionDetailHeader extends StatelessWidget {
  const _CollectionDetailHeader(this.id, this.book);
  final String id;
  final Map book;

  @override
  Widget build(BuildContext context) {
    final author = _collectionAuthor(book);
    return DecoratedBox(
      key: const ValueKey('favorites-detail-header'),
      decoration: BoxDecoration(
        color: LeafColors.surface.resolveFrom(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      _collectionTitle(book),
                      key: const ValueKey('favorites-detail-title'),
                      style: LeafTypography.sheetTitle.copyWith(height: 1.3),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (author.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Text(
                      author,
                      style: TextStyle(
                        color: LeafColors.muted.resolveFrom(context),
                        fontSize: 13,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  const SizedBox(height: 8),
                  _CollectionCountLine(
                    _collectionCounts(book),
                    key: const ValueKey('favorites-detail-counts'),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 13),
            _CollectionCover(
              id,
              book,
              key: ValueKey('favorites-detail-cover-$id'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CollectionExcerptCard extends StatelessWidget {
  const _CollectionExcerptCard({
    required this.saved,
    required this.hidden,
    required this.open,
  });
  final _SavedRecord saved;
  final bool hidden;
  final VoidCallback? open;

  @override
  Widget build(BuildContext context) {
    final foreground = LeafColors.foreground.resolveFrom(context);
    final muted = LeafColors.muted.resolveFrom(context);
    final source = saved.source;
    final quote = source.trim();
    final note = saved.note;
    final noteText = note.trim();
    final missing = !saved.hasAnchor
        ? '原文位置待核验'
        : hidden
        ? '需重新导入原书'
        : '';
    final excerpt = quote.isNotEmpty
        ? quote
        : saved.pdf && saved.hasAnchor
        ? '第 ${saved.offset + 1} 页'
        : saved.hasAnchor && !hidden
        ? '打开原文'
        : '没有保存摘录';
    final hasCopy = quote.isNotEmpty || noteText.isNotEmpty;
    final colorIndex = quote.isEmpty ? null : saved.colorIndex;
    final surface = LeafColors.surface.resolveFrom(context);
    final highlight = colorIndex == null || colorIndex == 5
        ? null
        : markerOn(colorIndex, surface);
    final underline = colorIndex == 5;
    final meta = TextStyle(
      color: muted,
      fontSize: 12,
      height: 1.48,
      fontFeatures: LeafTypography.numbers,
    );
    return DecoratedBox(
      key: ValueKey('favorite-record-${saved.kind.title}-${saved.ordinal}'),
      decoration: BoxDecoration(
        color: LeafColors.surface.resolveFrom(context),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.only(left: 13, right: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            ExcludeSemantics(
              child: SizedBox(
                width: 24,
                height: 24,
                child: Center(
                  child: saved.glyph != null
                      ? LeafGlyphIcon(saved.glyph!, size: 22)
                      : Icon(
                          CupertinoIcons.bubble_left,
                          size: 22,
                          color: LeafColors.brand.resolveFrom(context),
                        ),
                ),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: CupertinoButton(
                padding: const EdgeInsets.symmetric(vertical: 14),
                alignment: Alignment.centerLeft,
                onPressed: open,
                child: SizedBox(
                  width: double.infinity,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _HighlightedExcerpt(
                        text: excerpt,
                        maxLines: 6,
                        highlight: highlight,
                        underline: underline,
                        underlineColor: surface.computeLuminance() < .25
                            ? const Color(0xffff736c)
                            : readerUnderline,
                        style: TextStyle(
                          color: quote.isNotEmpty || saved.pdf
                              ? foreground
                              : saved.hasAnchor && !hidden
                              ? LeafColors.brand.resolveFrom(context)
                              : muted,
                          fontSize: 16,
                          height: 1.55,
                        ),
                      ),
                      if (noteText.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border(
                              left: BorderSide(
                                color: LeafColors.brand.resolveFrom(context),
                                width: 2,
                              ),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.only(left: 10),
                            child: Text(
                              noteText,
                              maxLines: 6,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: foreground,
                                fontSize: 15,
                                height: 1.48,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 2,
                        children: [
                          Text(saved.kind.title, style: meta),
                          if (saved.date.isNotEmpty)
                            Text(saved.date, style: meta),
                          if (missing.isNotEmpty) Text(missing, style: meta),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (hasCopy)
              _QuoteCopy(
                key: ObjectKey(saved.row),
                quote: source,
                note: note,
                compact: true,
              )
            else
              const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }
}

class _HighlightedExcerpt extends StatelessWidget {
  const _HighlightedExcerpt({
    required this.text,
    required this.style,
    this.maxLines,
    this.highlight,
    this.underline = false,
    this.underlineColor = readerUnderline,
  });
  final String text;
  final TextStyle style;
  final int? maxLines;
  final Color? highlight;
  final bool underline;
  final Color underlineColor;

  @override
  Widget build(BuildContext context) {
    if (highlight == null && !underline) {
      return Text(
        text,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    final merged = DefaultTextStyle.of(context).style.merge(style);
    return SizedBox(
      width: double.infinity,
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                key: const ValueKey('favorite-highlight-paint'),
                painter: _HighlightExcerptPainter(
                  text: text,
                  style: merged,
                  maxLines: maxLines,
                  highlight: highlight,
                  underline: underline,
                  underlineColor: underlineColor,
                  textScaler: MediaQuery.textScalerOf(context),
                  textDirection: Directionality.of(context),
                  locale: Localizations.maybeLocaleOf(context),
                ),
              ),
            ),
          ),
          Text(
            text,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ],
      ),
    );
  }
}

class _HighlightExcerptPainter extends CustomPainter {
  _HighlightExcerptPainter({
    required this.text,
    required this.style,
    required this.maxLines,
    required this.highlight,
    required this.underline,
    required this.underlineColor,
    required this.textScaler,
    required this.textDirection,
    required this.locale,
  });
  final String text;
  final TextStyle style;
  final int? maxLines;
  final Color? highlight;
  final bool underline;
  final Color underlineColor;
  final TextScaler textScaler;
  final TextDirection textDirection;
  final Locale? locale;

  @override
  void paint(Canvas canvas, Size size) {
    if (text.isEmpty) return;
    final paragraph = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: maxLines,
      ellipsis: '\u2026',
      textDirection: textDirection,
      textScaler: textScaler,
      locale: locale,
    )..layout(maxWidth: size.width);
    try {
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: text.length),
        boxHeightStyle: underline
            ? ui.BoxHeightStyle.tight
            : ui.BoxHeightStyle.includeLineSpacingMiddle,
      );
      if (highlight != null) {
        final paint = Paint()..color = highlight!;
        for (final box in boxes) {
          final rect = box.toRect();
          if (rect.isEmpty) continue;
          canvas.drawRRect(readerHighlightShape(rect), paint);
        }
      } else if (underline) {
        final paint = Paint()
          ..color = underlineColor
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.9;
        for (final box in boxes) {
          final rect = box.toRect();
          if (rect.isEmpty) continue;
          canvas.drawLine(
            Offset(rect.left, rect.bottom - 1),
            Offset(rect.right, rect.bottom - 1),
            paint,
          );
        }
      }
    } finally {
      paragraph.dispose();
    }
  }

  @override
  bool shouldRepaint(_HighlightExcerptPainter old) =>
      old.text != text ||
      old.style != style ||
      old.maxLines != maxLines ||
      old.highlight != highlight ||
      old.underline != underline ||
      old.underlineColor != underlineColor ||
      old.textScaler != textScaler ||
      old.textDirection != textDirection ||
      old.locale != locale;
}

/// A read-only projection over the library's existing bookmarks and marks.
/// The embedded route is the overview; a book gets its own back-stack entry.
