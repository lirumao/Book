part of '../main.dart';

class RangeDrag {
  RangeDrag(this.anchor, this.moving, this.finger, this.caret);
  final int anchor;
  final int moving;
  final Offset finger, caret;
  bool moved = false;

  (int, int) span((int, int) glyph) {
    // The far edge never moves, even when the finger crosses it.
    if (glyph.$1 < anchor) return (glyph.$1, anchor);
    return (anchor, glyph.$2);
  }
}

class Piece {
  final Block block;
  final double top, skip, height;
  final int a, b;
  TextPainter? tp;
  Piece(this.block, this.top, this.skip, this.height, this.a, this.b);
}

// Counting never constructs Piece objects or an empty list per page.
(WeakReference<Book>, String, List<int>)? _hotFolioTable;

void _pruneDeadHotFolios() {
  final hot = _hotFolioTable;
  if (hot != null && hot.$1.target == null) {
    _hotFolioTable = null;
  }
}

void _rememberHotFolios(Layout l, List<int> starts) {
  _pruneDeadHotFolios();
  if (l.book.pdf == 0 &&
      starts.isNotEmpty &&
      (starts.length + 1) * 4 <= _maxFolioBytes) {
    final key = _layoutGeometryKey(l);
    final hot = _hotFolioTable;
    if (hot != null &&
        identical(hot.$1.target, l.book) &&
        hot.$2 == key &&
        identical(hot.$3, starts)) {
      return;
    }
    _hotFolioTable = (WeakReference(l.book), key, starts);
  }
}

class _FolioPages extends ListBase<List<Piece>> {
  _FolioPages(this.count);
  int count;
  @override
  int get length => count;
  @override
  set length(int value) => throw UnsupportedError('count-only pages');
  @override
  List<Piece> operator [](int index) {
    RangeError.checkValidIndex(index, this);
    return const <Piece>[];
  }

  @override
  void operator []=(int index, List<Piece> value) =>
      throw UnsupportedError('count-only pages');
}

class Layout {
  final Book book;
  final Size size;
  final RowData style;
  List<List<Piece>> pages = [[]];
  List<int> starts;
  final int firstBlock;
  final bool _foliosOnly;
  Layout(this.book, this.size, this.style)
    : firstBlock = 0,
      starts = book.pdf > 0 ? IdentityIntList(book.pdf) : [0],
      _foliosOnly = false {
    if (book.pdf > 0) {
      pages = _FolioPages(book.pdf);
      complete = true;
    }
  }
  // A counting cursor resumes at a whole-paragraph boundary. The prefix
  // contains sealed offsets and the open page's state, never display geometry.
  Layout.folios(this.book, this.size, this.style, {FolioCheckpoint? checkpoint})
    : firstBlock = 0,
      starts = checkpoint == null ? [0] : List<int>.of(checkpoint.starts),
      _foliosOnly = true {
    if (checkpoint != null) {
      if (!checkpoint.validFor(book)) {
        throw ArgumentError('Invalid folio checkpoint for book');
      }
      _resumeBlock = _checkpointBlock = checkpoint.block;
      _checkpointCount = starts.length;
      _resumeY = _checkpointY = checkpoint.y;
      _resumeHasContent = _checkpointHasContent = checkpoint.hasContent;
    }
    pages = _FolioPages(starts.length);
  }

  int _resumeBlock = 0, _checkpointBlock = 0, _checkpointCount = 0;
  double _resumeY = 46, _checkpointY = 46;
  bool _resumeHasContent = false, _checkpointHasContent = false;
  int get folioCheckpointLength =>
      windowed || book.pdf > 0 ? 0 : _checkpointCount;

  FolioCheckpoint? folioCheckpoint() {
    if (folioCheckpointLength <= 1) return null;
    return FolioCheckpoint._(
      book.length,
      _checkpointBlock,
      book.blocks[_checkpointBlock].start,
      _checkpointY,
      _checkpointHasContent,
      starts.sublist(0, _checkpointCount),
    );
  }

  Layout._fromBlock(this.book, this.size, this.style, this.firstBlock)
    : starts = [book.blocks[firstBlock].start],
      _foliosOnly = false;

  bool get windowed => firstBlock != 0;
  int get baseOffset => starts.first;

  /// Only reuse a boundary already defined as a forced page start by
  /// canonical pagination. Ordinary TOC anchors do not qualify.
  static int chapterBlockAt(Book book, int offset) {
    if (book.pdf > 0 || book.chapterStarts.isEmpty) return 0;
    final anchors = book.sortedChapterStarts;
    var low = 0, high = anchors.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (anchors[mid] <= offset) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    if (low == 0 || anchors[low - 1] == 0) return 0;
    final start = anchors[low - 1];
    low = 0;
    high = book.blocks.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      if (book.blocks[mid].start < start) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low < book.blocks.length && book.blocks[low].start == start
        ? low
        : 0;
  }

  bool canShowOffset(int offset) =>
      offset >= baseOffset && isSealed(book.pageAt(starts, offset));
  String? exactFolioAt(int offset) => !windowed && canShowOffset(offset)
      ? '${book.pageAt(starts, offset) + 1}'
      : null;
  double get margin => (style['margin'] ?? 24).toDouble();
  double get width => max(24.0, size.width - 2 * margin);
  double get font => (style['size'] ?? 19).toDouble();
  Color get paper => _readerPaper(style);
  Color get ink => bookReaderInk(paper);
  // This is an opaque ink, not semitransparent body text. White paper uses
  // the same metadata color in both picture layers and the reader controls.
  Color get folioInk => paper == _whitePaper
      ? _whiteFolioInk
      : Color.alphaBlend(ink.withValues(alpha: .74), paper);
  static final _cjk = RegExp(r'[㐀-鿿]');
  static final _numberedNote = RegExp(
    r'^\s*(?:[\[［〔【(（]?[0-9０-９]{1,8}[\]］〕】)）]?|[①-⑳㉑-㉟㊱-㊿⁰¹²³⁴⁵⁶⁷⁸⁹]+|[*†‡※]+)\s*$',
  );
  static final _prefixIndent = RegExp(r'^[\u3000]+');

  int get indent => (style['indent'] as num?)?.toInt().clamp(-1, 4) ?? -1;
  bool hasImage(Block b) => b.image != null || b.imagePath != null;

  double _indentWidthFor(Block b, int authoredBlank, bool? isChinese) {
    if (!b.prose || b.level != 0) return 0;
    if (indent < 0 && authoredBlank > 0) return 0;
    final target = indent >= 0
        ? indent.toDouble()
        : (b.indentEm ??
              ((isChinese ?? _cjk.hasMatch(b.text)) ? 2.0 : 0.0));
    final em = target.clamp(0.0, 12.0);
    // Very narrow viewports must still have room for actual text.
    return min(font * em, max(0.0, width - font * 2));
  }

  double indentWidth(Block b) {
    if (!b.prose || b.level != 0) return 0;
    final authoredBlank =
        _prefixIndent.firstMatch(b.text)?.group(0)?.length ?? 0;
    return _indentWidthFor(b, authoredBlank, null);
  }

  int prefix(Block b) => indentWidth(b) > 0 ? 1 : 0;

  int suppressedIndent(Block b) => b.prose && b.level == 0 && indent >= 0
      ? (_prefixIndent.firstMatch(b.text)?.group(0)?.length ?? 0)
      : 0;

  TextPainter painter(Block b) {
    final heading = b.level > 0, small = b.level == -2;
    final subtitle = b.role == 'subtitle';
    final romanOffset = b.romanSubtitleOffset;
    final literal = b.role == 'pre' || b.role == 'verse' || b.role == 'table';
    final baseSize =
        font *
        (heading
            ? (b.level == 1 ? 1.48 : 1.22)
            : subtitle
            ? .72
            : small
            ? .78
            : 1);
    final base = TextStyle(
      fontFamily: literal && b.role == 'pre'
          ? 'monospace'
          : readerFamily(style),
      fontFamilyFallback: readerFontFallback(style),
      color: ink.withValues(
        alpha: subtitle
            ? .70
            : small
            ? .75
            : 1,
      ),
      fontSize: baseSize,
      height: heading || subtitle ? 1.42 : (style['height'] ?? 1.68).toDouble(),
      fontWeight: heading || style['bold'] == true
          ? FontWeight.bold
          : subtitle
          ? FontWeight.w500
          : FontWeight.normal,
      letterSpacing: literal ? 0 : (style['letter'] ?? 0).toDouble(),
      wordSpacing: literal ? 0 : (style['word'] ?? 0).toDouble(),
      leadingDistribution: TextLeadingDistribution.even,
    );
    // Never replace source characters with WORD JOINER. It prevents the
    // engine from breaking CJK and can produce clipped out-of-view glyphs.
    //
    // When CJK and spaced Latin words are mixed the native platform's
    // space-only justification can distribute almost an entire line at one
    // ASCII space. Favor the normal ragged edge in that case.
    final chinese = _cjk.hasMatch(b.text);
    final authoredBlank = b.prose && b.level == 0
        ? (_prefixIndent.firstMatch(b.text)?.group(0)?.length ?? 0)
        : 0;
    final indentPx = _indentWidthFor(b, authoredBlank, chinese);
    final suppressed = b.prose && b.level == 0 && indent >= 0
        ? authoredBlank
        : 0;
    final TextSpan rootSpan;
    if (b.runs.isEmpty &&
        b.links.isEmpty &&
        suppressed == 0 &&
        romanOffset == null) {
      rootSpan = indentPx > 0
          ? TextSpan(
              style: base,
              children: [
                WidgetSpan(
                  child: SizedBox(width: indentPx),
                  alignment: PlaceholderAlignment.baseline,
                  baseline: TextBaseline.alphabetic,
                ),
                TextSpan(text: b.text),
              ],
            )
          : TextSpan(style: base, text: b.text);
    } else {
      final cuts = <int>{0, b.text.length, suppressed, ?romanOffset};
      for (final r in b.runs) {
        cuts.add(r.start.clamp(0, b.text.length));
        cuts.add(r.end.clamp(0, b.text.length));
      }
      final resolved = b.links.where((l) => l.target != null).toList();
      for (final link in resolved) {
        cuts.add(link.start.clamp(0, b.text.length));
        cuts.add(link.end.clamp(0, b.text.length));
      }
      // EPUB's inline builder emits ordered, disjoint slices. Walk each
      // stream once. Other callers with overlapping ranges keep the old
      // precedence rather than silently dropping styles.
      bool disjoint<T>(
        List<T> spans,
        int Function(T) start,
        int Function(T) end,
      ) {
        int last = 0;
        for (final span in spans) {
          if (start(span) < last || end(span) <= start(span)) return false;
          last = end(span);
        }
        return true;
      }

      final orderedRuns = disjoint(b.runs, (r) => r.start, (r) => r.end);
      final orderedLinks = disjoint(resolved, (l) => l.start, (l) => l.end);
      int runIndex = 0, linkIndex = 0;
      BookLink? lastSizedLink;
      var numberedNote = false;
      final sorted = cuts.toList()..sort();
      final text = <InlineSpan>[
        if (indentPx > 0)
          WidgetSpan(
            child: SizedBox(width: indentPx),
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
          ),
      ];
      for (var i = 0; i + 1 < sorted.length; i++) {
        final start = sorted[i], end = sorted[i + 1];
        var spanStyle = const TextStyle();
        TextStyle applyRun(TextStyle value, InlineRun r) {
          if (r.bold) value = value.copyWith(fontWeight: FontWeight.bold);
          if (r.italic) value = value.copyWith(fontStyle: FontStyle.italic);
          if (r.underline)
            value = value.copyWith(decoration: TextDecoration.underline);
          if (r.code) value = value.copyWith(fontFamily: 'monospace');
          if (r.subscript || r.superscript)
            value = value.copyWith(
              fontSize: baseSize * .76,
              fontFeatures: [
                r.superscript
                    ? const ui.FontFeature.superscripts()
                    : const ui.FontFeature.subscripts(),
              ],
            );
          return value;
        }

        if (orderedRuns) {
          while (runIndex < b.runs.length && b.runs[runIndex].end <= start) {
            runIndex++;
          }
          if (runIndex < b.runs.length && b.runs[runIndex].start <= start) {
            spanStyle = applyRun(spanStyle, b.runs[runIndex]);
          }
        } else {
          for (final r in b.runs) {
            if (r.start <= start && start < r.end) {
              spanStyle = applyRun(spanStyle, r);
            }
          }
        }
        BookLink? link;
        if (orderedLinks) {
          while (linkIndex < resolved.length &&
              resolved[linkIndex].end <= start) {
            linkIndex++;
          }
          if (linkIndex < resolved.length &&
              resolved[linkIndex].start <= start) {
            link = resolved[linkIndex];
          }
        } else {
          link = resolved
              .where((l) => l.start <= start && start < l.end)
              .firstOrNull;
        }
        if (link != null) {
          final target = link.target!;
          final isNote =
              target.isFootnote || (target.note?.trim().isNotEmpty ?? false);
          spanStyle = spanStyle.copyWith(
            color: LeafReaderSemanticTokens.linkFor(paper),
            decoration: isNote ? TextDecoration.none : TextDecoration.underline,
          );
          if (link != lastSizedLink) {
            lastSizedLink = link;
            numberedNote =
                isNote &&
                link.start >= 0 &&
                link.end <= b.text.length &&
                link.start < link.end &&
                link.end - link.start <= 24 &&
                _numberedNote.hasMatch(b.text.substring(link.start, link.end));
          }
          if (numberedNote) {
            spanStyle = spanStyle.copyWith(
              fontSize: baseSize * .60,
              fontWeight: FontWeight.w500,
              letterSpacing: 0,
            );
          }
        }
        if (romanOffset != null && start >= romanOffset) {
          spanStyle = spanStyle.copyWith(
            fontSize: font * .72,
            fontWeight: FontWeight.w500,
            color: ink.withValues(alpha: .70),
          );
        }
        if (end <= suppressed) {
          // Preserve the real UTF-16 offsets while honoring an explicit setting
          // for books that encode indentation as full-width spaces.
          spanStyle = spanStyle.copyWith(
            fontSize: .01,
            letterSpacing: 0,
            wordSpacing: 0,
          );
        }
        text.add(
          TextSpan(text: b.text.substring(start, end), style: spanStyle),
        );
      }
      rootSpan = TextSpan(style: base, children: text);
    }
    final mixed = chinese && b.text.contains(' ');
    final align = b.level == 1 || subtitle || romanOffset != null
        ? TextAlign.center
        : switch (b.alignment) {
            'center' => TextAlign.center,
            'right' || 'end' => TextAlign.right,
            'left' || 'start' => TextAlign.left,
            'justify' when !mixed => TextAlign.justify,
            _ =>
              heading || literal || mixed
                  ? TextAlign.left
                  : small
                  ? TextAlign.center
                  : b.prose
                  ? TextAlign.justify
                  : TextAlign.left,
          };
    final tp = TextPainter(
      text: rootSpan,
      locale: chinese ? const Locale('zh', 'CN') : const Locale('en'),
      textDirection: TextDirection.ltr,
      textAlign: align,
    );
    if (indentPx > 0) {
      tp.setPlaceholderDimensions([
        PlaceholderDimensions(
          size: Size(indentPx, 0),
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          baselineOffset: 0,
        ),
      ]);
    }
    tp.layout(minWidth: width, maxWidth: width);
    return tp;
  }

  // Geometry owns no painter. A bounded pool hands exact measured painters to
  // the first visible Piece; eviction/disposal never touches a live Piece.
  final _measured = LinkedHashMap<Block, TextPainter>.identity();
  int _measuredUnits = 0;
  static const _painterUnits = 128 * 1024;
  static const _maxOversizedPainterUnits = 512 * 1024;
  static const _painterCount = 64;
  Block? _oversizedBlock;
  TextPainter? _oversizedPainter;
  VoidCallback? _releaseStepPainter;
  int _painterWeight(Block b) =>
      b.text.length + 16 * (b.runs.length + b.links.length);

  TextPainter takeMeasuredPainter(Block b) {
    if (identical(_oversizedBlock, b) && _oversizedPainter != null) {
      final tp = _oversizedPainter!;
      _oversizedBlock = null;
      _oversizedPainter = null;
      return tp;
    }
    final tp = _measured.remove(b);
    if (tp == null) return painter(b);
    _measuredUnits -= _painterWeight(b);
    return tp;
  }

  void _rememberPainter(Block b, TextPainter tp) {
    final weight = _painterWeight(b);
    if (weight > _painterUnits) {
      if (weight <= _maxOversizedPainterUnits) {
        if (!identical(_oversizedPainter, tp)) _oversizedPainter?.dispose();
        _oversizedBlock = b;
        _oversizedPainter = tp;
      } else {
        tp.dispose();
      }
      return;
    }
    final previous = _measured.remove(b);
    if (previous != null) {
      _measuredUnits -= weight;
      previous.dispose();
    }
    while (_measured.isNotEmpty &&
        (_measured.length >= _painterCount ||
            _measuredUnits + weight > _painterUnits)) {
      final first = _measured.keys.first;
      _measuredUnits -= _painterWeight(first);
      _measured.remove(first)!.dispose();
    }
    _measured[b] = tp;
    _measuredUnits += weight;
  }

  void discardMeasuredPainters() {
    _releaseStepPainter?.call();
    _oversizedPainter?.dispose();
    _oversizedBlock = null;
    _oversizedPainter = null;
    for (final tp in _measured.values) {
      tp.dispose();
    }
    _measured.clear();
    _measuredUnits = 0;
  }

  // Each rendered Piece leases the paragraph painter from this Layout.
  // Adjacent pages of a split paragraph share shaping and line geometry;
  // releasing either page cannot invalidate the other page's hit testing.
  final _visiblePainters = Map<Block, (TextPainter, int)>.identity();

  void preparePiecePainter(Piece piece) {
    if (piece.tp != null || hasImage(piece.block)) return;
    final block = piece.block;
    final lease = _visiblePainters[block];
    if (lease == null) {
      final tp = takeMeasuredPainter(block);
      _visiblePainters[block] = (tp, 1);
      piece.tp = tp;
    } else {
      _visiblePainters[block] = (lease.$1, lease.$2 + 1);
      piece.tp = lease.$1;
    }
  }

  void _releasePiecePainter(Piece piece) {
    final tp = piece.tp;
    if (tp == null) return;
    piece.tp = null;
    final lease = _visiblePainters[piece.block];
    if (lease == null || !identical(lease.$1, tp)) {
      // Also supports independently installed painters in test fixtures.
      tp.dispose();
      return;
    }
    if (lease.$2 == 1) {
      _visiblePainters.remove(piece.block);
      tp.dispose();
    } else {
      _visiblePainters[piece.block] = (tp, lease.$2 - 1);
    }
  }

  Iterator<void>? _cursor;
  Timer? _folioWaitTimer;
  Completer<void>? _folioWait;

  void _cancelFolioWait() {
    _folioWaitTimer?.cancel();
    _folioWaitTimer = null;
    final waiting = _folioWait;
    _folioWait = null;
    waiting?.complete();
  }

  Future<void> _waitFolioFrame({required bool busy}) {
    // Idle pagination used to sleep 5x the layout budget even with no frames
    // pending. Yield to input/I/O every slice, and back off only under load.
    final gate = Completer<void>();
    _folioWait = gate;
    _folioWaitTimer = Timer(
      busy
          ? Duration(microseconds: foregroundBudgetMicros * 5)
          : const Duration(milliseconds: 1),
      _cancelFolioWait,
    );
    return gate.future;
  }

  bool complete = false;
  bool _folioWriteQueued = false;
  String? _cachedGeometryKey;
  (String, String)? _cachedSectionGeometryKey;
  _ExactLayoutState _exactLayoutState = _ExactLayoutState.unscheduled;
  int _exactLayoutFailures = 0;
  DateTime? _exactLayoutRetryAfter;
  bool _exactLayoutDiskCheckedMissing = false;
  @visibleForTesting
  int debugExactLayoutEncodeCount = 0;
  @visibleForTesting
  String get debugExactLayoutState => _exactLayoutState.name;
  bool isSealed(int index) =>
      index >= 0 &&
      (index < pages.length - 1 || (complete && index < pages.length));
  String pageLabel(int index) => windowed
      ? '页码计算中'
      : complete
      ? '${index + 1} / ${pages.length}'
      : '${index + 1}';

  Future<void> prepare(int position, int ahead, bool Function() alive) =>
      _pump(alive, () => isSealed(book.pageAt(starts, position) + ahead));

  Future<void> ensurePage(int index, bool Function() alive) =>
      _pump(alive, () => isSealed(index));

  int foregroundBudgetMicros = 5500;

  Future<void> build(
    bool Function() alive, {
    bool background = false,
    VoidCallback? onProgress,
  }) => _pump(
    alive,
    () => complete,
    background: background,
    onProgress: onProgress,
  );

  Future<void> _pump(
    bool Function() alive,
    bool Function() ready, {
    bool background = false,
    VoidCallback? onProgress,
  }) async {
    if (complete || ready() || !alive()) return;
    var notified = starts.length;
    final pulse = Stopwatch()..start();
    _cursor ??= _pageSteps().iterator;
    // The foreground chooses 20% of the actual display refresh budget.
    // During idle, use that same bounded slice rather than half of it.
    final budget = foregroundBudgetMicros;
    Future<void> nextSlice() async {
      if (!background) {
        await Future<void>.delayed(Duration.zero);
        return;
      }
      final scheduler = SchedulerBinding.instance;
      do {
        await _waitFolioFrame(
          busy:
              scheduler.hasScheduledFrame ||
              scheduler.transientCallbackCount > 0,
        );
      } while (alive() && scheduler.transientCallbackCount > 0);
    }

    if (background) await nextSlice();
    final timer = Stopwatch()..start();
    while (alive() && !complete && !ready()) {
      final stepStart = timer.elapsedMicroseconds;
      if (!_cursor!.moveNext()) {
        complete = true;
        _cursor = null;
        onProgress?.call();
        break;
      }
      final elapsed = timer.elapsedMicroseconds;
      if (elapsed - stepStart > budget) {
        trace.Timeline.instantSync(
          'Lanjian.layout.long-step',
          arguments: {
            'us': elapsed - stepStart,
            'budget': budget,
            'background': background,
          },
        );
      }
      if (elapsed >= budget) {
        if (onProgress != null &&
            starts.length != notified &&
            pulse.elapsedMilliseconds >= 180) {
          notified = starts.length;
          pulse.reset();
          onProgress();
        }
        await nextSlice();
        timer.reset();
      }
    }
  }

  Iterable<void> _pageSteps() sync* {
    if (book.pdf > 0) return;
    double y = _resumeY, limit = size.height - 48;
    var hasContent = _resumeHasContent;
    void advance(int p) {
      if (hasContent) {
        // Counting a large book must not retain old display geometry.
        if (_foliosOnly) {
          (pages as _FolioPages).count++;
        } else {
          pages.add([]);
        }
        starts.add(p);
      }
      y = 46;
      hasContent = false;
    }

    final chapterStops = book.chapterStarts;
    for (
      var blockIndex = max(firstBlock, _resumeBlock);
      blockIndex < book.blocks.length;
      blockIndex++
    ) {
      final b = book.blocks[blockIndex];
      final chapter = chapterStops.contains(b.start);
      if (chapter && hasContent) advance(b.start);
      // The next block is unprocessed. All earlier page starts are sealed;
      // the open page needs only its exact y and occupancy for further counting.
      // This is valid even for TXT files without a single chapter heading.
      if (!windowed && blockIndex > 0) {
        _checkpointBlock = blockIndex;
        _checkpointCount = starts.length;
        _checkpointY = y;
        _checkpointHasContent = hasContent;
      }
      if (chapter) yield null;
      if (hasImage(b)) {
        double h = max(12.0, min(limit - 50, width * 1.08));
        if (y + h > limit && hasContent) {
          advance(b.start);
          yield null;
        }
        if (!_foliosOnly)
          pages.last.add(Piece(b, y, 0, h, b.start, b.start + 1));
        hasContent = true;
        y += h + 8;
        yield null;
        continue;
      }
      TextPainter? tp;
      var leasedInVisible = false;
      if (!_foliosOnly) {
        final existing = _visiblePainters[b];
        if (existing != null) {
          tp = existing.$1;
          _visiblePainters[b] = (tp, existing.$2 + 1);
        } else {
          tp = takeMeasuredPainter(b);
          _visiblePainters[b] = (tp, 1);
        }
        leasedInVisible = true;
      } else {
        tp = takeMeasuredPainter(b);
      }
      void releaseStep({required bool keepMeasured}) {
        final active = tp;
        if (active == null) return;
        tp = null;
        _releaseStepPainter = null;
        if (leasedInVisible) {
          leasedInVisible = false;
          final lease = _visiblePainters[b];
          if (lease != null && identical(lease.$1, active)) {
            if (lease.$2 == 1) {
              _visiblePainters.remove(b);
              if (keepMeasured) {
                _rememberPainter(b, active);
              } else {
                active.dispose();
              }
            } else {
              _visiblePainters[b] = (active, lease.$2 - 1);
            }
            return;
          }
        }
        if (!keepMeasured || _foliosOnly) {
          active.dispose();
        } else {
          _rememberPainter(b, active);
        }
      }

      final initialTp = tp!;
      _releaseStepPainter = () => releaseStep(keepMeasured: false);
      final lines = initialTp.computeLineMetrics();
      final heading = b.level > 0;
      final next = blockIndex + 1 < book.blocks.length
          ? book.blocks[blockIndex + 1]
          : null;
      final hasSubtitle = heading && next?.role == 'subtitle';
      final gap = hasSubtitle
          ? font * .18
          : b.role == 'subtitle'
          ? font * .85
          : heading
          ? font * .72
          : font * .42;
      final totalHeight = initialTp.height;
      // Use absolute line positions from the same paragraph that gets painted.
      double boundary(int n) => n == 0
          ? 0
          : n == lines.length
          ? totalHeight
          : lines[n].baseline - lines[n].ascent;
      // Query line boundary offsets lazily only at actual split points, caching
      // queried lines while preserving exact UTF-16 clamping semantics.
      int? hidden;
      Map<int, int>? queriedOffsets;
      int lineStartOffset(int lineIndex, int minOffset) {
        if (lineIndex <= 0) return 0;
        if (lineIndex >= lines.length) return b.text.length;
        final cached = queriedOffsets?[lineIndex];
        if (cached != null) return cached < minOffset ? minOffset : cached;
        var active = tp;
        if (active == null) {
          if (!_foliosOnly) {
            final existing = _visiblePainters[b];
            if (existing != null) {
              active = existing.$1;
              _visiblePainters[b] = (active, existing.$2 + 1);
            } else {
              active = takeMeasuredPainter(b);
              _visiblePainters[b] = (active, 1);
            }
            leasedInVisible = true;
          } else {
            active = takeMeasuredPainter(b);
          }
          tp = active;
          _releaseStepPainter = () => releaseStep(keepMeasured: false);
        }
        final h = hidden ??= prefix(b);
        final line = lines[lineIndex];
        final probe = Offset(
          line.left + max(.25, line.width * .5),
          line.baseline + (line.descent - line.ascent) / 2,
        );
        final computed =
            (active.getLineBoundary(active.getPositionForOffset(probe)).start -
                    h)
                .clamp(minOffset, b.text.length);
        (queriedOffsets ??= <int, int>{})[lineIndex] = computed;
        return computed;
      }

      if (heading) {
        final lead = font * (style['height'] ?? 1.68).toDouble();
        var keep = 10 + totalHeight + gap + lead * 2;
        if (hasSubtitle) {
          final subtitle = next!;
          final subtitlePainter = takeMeasuredPainter(subtitle);
          keep += subtitlePainter.height + font * .85;
          _rememberPainter(subtitle, subtitlePainter);
        }
        if (y + keep > limit && hasContent) {
          advance(b.start);
          yield null;
        }
        if (y + totalHeight + gap + lead * 2 + 16 <= limit) {
          y += !hasContent ? 8 : 10;
        }
      }
      int from = 0;
      for (int j = 0; j < lines.length;) {
        final off = boundary(j);
        int last = j;
        while (last < lines.length &&
            y + boundary(last + 1) - off <= limit + .001) {
          last++;
        }
        if (last == j && !hasContent) last++;
        final taken = last - j, left = lines.length - last;
        if (hasContent &&
            (taken == 0 ||
                (left > 0 && taken == 1) ||
                (left == 1 && taken == 2 && totalHeight - off <= limit - 46))) {
          advance(b.start + from);
          yield null;
          continue;
        }
        if (left == 1 && taken >= 3) last--;
        final h = boundary(last) - off;
        final end = last == lines.length
            ? b.text.length
            : lineStartOffset(last, from);
        if (!_foliosOnly)
          pages.last.add(Piece(b, y, off, h, b.start + from, b.start + end));
        hasContent = true;
        from = end;
        y += h;
        j = last;
        if (j < lines.length) {
          advance(b.start + from);
          yield null;
        }
      }
      releaseStep(keepMeasured: !_foliosOnly);
      y += gap;
      yield null;
    }
  }

  void free(int i) {
    final pgs = pages;
    if (pgs is _FolioPages) return;
    if (pgs is _IndexedPages) {
      pgs.freePage(i, _releasePiecePainter);
      return;
    }
    for (final p in pgs[i]) {
      _releasePiecePainter(p);
    }
  }

  final _stripOffsets = <double>[0];
  int get sealedStrips => complete ? pages.length : max(0, pages.length - 1);
  double get stripInset => book.pdf == 0 ? 46 : 0;
  double get _stripCapacity => max(1.0, size.height - (book.pdf == 0 ? 94 : 0));

  void _ensureStripOffsets() {
    if (book.pdf > 0) return;
    final target = sealedStrips;
    final current = _stripOffsets.length - 1;
    if (current >= target) return;
    final p = pages;
    final inset = stripInset;
    final capacity = _stripCapacity;
    final minExtent = min(44.0, capacity);
    var acc = _stripOffsets.last;
    if (p is _IndexedPages) {
      for (var i = current; i < target; i++) {
        var extent = p.contentBottom(i) - inset + 8;
        if (extent < minExtent) {
          extent = minExtent;
        } else if (extent > capacity) {
          extent = capacity;
        }
        acc += extent;
        _stripOffsets.add(acc);
      }
      return;
    }
    for (var i = current; i < target; i++) {
      var bottom = inset;
      for (final item in p[i]) {
        final edge = item.top + item.height;
        if (edge > bottom) bottom = edge;
      }
      var extent = bottom - inset + 8;
      if (extent < minExtent) {
        extent = minExtent;
      } else if (extent > capacity) {
        extent = capacity;
      }
      acc += extent;
      _stripOffsets.add(acc);
    }
  }

  double get stripTotal {
    if (book.pdf > 0) return sealedStrips * _stripCapacity;
    _ensureStripOffsets();
    return _stripOffsets.last;
  }

  double stripStart(int i) {
    if (book.pdf > 0) return i * _stripCapacity;
    _ensureStripOffsets();
    return _stripOffsets[i];
  }

  double stripHeight(int i) =>
      book.pdf > 0 ? _stripCapacity : stripStart(i + 1) - stripStart(i);
  int stripAt(double offset) {
    if (book.pdf > 0) {
      final count = sealedStrips;
      if (count <= 0 || offset <= 0) return 0;
      final cap = _stripCapacity;
      var idx = (offset / cap).floor();
      if (idx >= count) return count - 1;
      if (idx < count - 1 && (idx + 1) * cap <= offset) idx++;
      if (idx > 0 && idx * cap > offset) idx--;
      return idx;
    }
    _ensureStripOffsets();
    var start = 0, end = sealedStrips;
    while (start < end) {
      final mid = (start + end) >> 1;
      if (_stripOffsets[mid + 1] <= offset) {
        start = mid + 1;
      } else {
        end = mid;
      }
    }
    return min(start, max(0, sealedStrips - 1));
  }

  int end(int i) => i + 1 < starts.length ? starts[i + 1] : book.length;
  Offset origin(Piece p) => Offset(margin, p.top - p.skip);
  Rect area(Piece p) => Rect.fromLTWH(margin - 2, p.top, width + 4, p.height);
  List<Rect> rects(int i, int a, int b, {bool fullLine = false}) {
    List<Rect> out = [];
    for (var p in pages[i]) {
      if (p.tp == null || a >= p.b || b <= p.a) continue;
      int start = p.block.start;
      for (var box in p.tp!.getBoxesForSelection(
        TextSelection(
          baseOffset: max(p.a, a) - start + prefix(p.block),
          extentOffset: min(p.b, b) - start + prefix(p.block),
        ),
        boxHeightStyle: fullLine
            ? ui.BoxHeightStyle.includeLineSpacingMiddle
            : ui.BoxHeightStyle.tight,
      )) {
        var r = box.toRect().shift(origin(p)).intersect(area(p));
        if (!r.isEmpty) out.add(r);
      }
    }
    return out;
  }

  (int, int)? dragGlyph(int i, Offset o) {
    Piece? nearest;
    var distance = double.infinity;
    for (final p in pages[i]) {
      if (p.tp == null || p.b <= p.a) continue;
      final r = area(p);
      final d = o.dy < r.top
          ? r.top - o.dy
          : o.dy > r.bottom
          ? o.dy - r.bottom
          : 0.0;
      if (d < distance) {
        distance = d;
        nearest = p;
      }
    }
    if (nearest == null) return null;
    final p = nearest;
    final r = area(p);
    final offset =
        Offset(
          o.dx.clamp(margin, margin + width - .01),
          o.dy.clamp(r.top + .1, max(r.top + .1, r.bottom - .1)),
        ) -
        origin(p);
    final tp = p.tp!;
    final glyph = tp.getClosestGlyphForOffset(offset);
    final hidden = prefix(p.block), start = p.block.start;
    final raw =
        glyph?.graphemeClusterCodeUnitRange.start ??
        tp.getPositionForOffset(offset).offset;
    final k = (raw + start - hidden).clamp(p.a, p.b - 1);
    final selected = cluster(p.block.text, k - start);
    return (max(p.a, selected.$1 + start), min(p.b, selected.$2 + start));
  }

  (int, int)? hit(int i, Offset o, {bool word = false}) {
    for (final p in pages[i]) {
      if (p.tp == null || p.b <= p.a || !area(p).inflate(4).contains(o)) {
        continue;
      }
      final t = p.tp!, offset = o - origin(p);
      var pos = t.getPositionForOffset(offset);
      final glyph = t.getClosestGlyphForOffset(offset);
      if (glyph != null &&
          glyph.graphemeClusterLayoutBounds.inflate(1).contains(offset)) {
        pos = TextPosition(offset: glyph.graphemeClusterCodeUnitRange.start);
      }
      int n = p.block.start, hidden = prefix(p.block);
      if (pos.offset < hidden) return null; // Indent has no selectable content.
      if (word) {
        final r = t.getWordBoundary(pos);
        if (r.isValid && !r.isCollapsed) {
          final start = max(p.a, n + r.start - hidden);
          final end = min(p.b, n + r.end - hidden);
          if (start < end) return (start, end);
        }
      }
      var v = cluster(
        p.block.text,
        min(p.b - n - 1, max(p.a - n, pos.offset - hidden)),
      );
      return (v.$1 + n, v.$2 + n);
    }
    return null;
  }
}

// Header and folio use the same paper-local coordinates in the flat page
// and in its curl raster. Never draw a folio over the animated page widget.
void _paintPaperLabel(
  Canvas canvas,
  Size size,
  String label,
  Color ink,
  double top,
  double maxWidth,
) {
  final painter = TextPainter(
    text: TextSpan(
      text: label,
      style: TextStyle(
        fontFamily: appFontFamily(settings),
        fontFamilyFallback: appFontFallback(settings),
        fontSize: 12,
        color: ink,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: maxWidth);
  painter.paint(canvas, Offset((size.width - painter.width) * .5, top));
  painter.dispose();
}

