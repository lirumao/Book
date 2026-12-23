part of 'main.dart';

const _epubHeadMinBytes = 4 * 1024 * 1024;
final _epubHeads = <String, Book>{};

Future<Book?> _loadEpubHead(String id, String title) async {
  final cached = _epubHeads[id];
  if (cached != null) return cached;
  try {
    final staged = await bridge.invokeMapMethod<String, dynamic>(
      'epubFirstChapter',
      id,
    );
    if (staged == null) return null;
    final path = staged['folder'] as String;
    try {
      final index = Map<String, int>.from(staged['entries'] as Map);
      final b = await compute(
        (p) => epubFromFiles(p.$1, p.$2, p.$3, firstLinearOnly: true),
        (title, path, index),
      );
      // Fall back rather than making a giant opening chapter a new bottleneck.
      if (b.length > 480000 || b.blocks.length > 8500) return null;
      final spine = List<String>.from(staged['spine'] as List? ?? const []);
      if (b.authoredNavigation.isEmpty && spine.length > 1) {
        final firstPath = _loadedEpubPath(b);
        b.authoredNavigation = [
          for (var i = 0; i < spine.length && i < maxChapterEntries; i++)
            ChapterEntry(
              spine[i] == firstPath && b.toc.isNotEmpty
                  ? b.toc.first.$2
                  : '第 ${i + 1} 节',
              0,
              spine[i] == firstPath ? 0 : null,
              href: spine[i],
              fragment: '',
            ),
        ];
      }
      _epubHeads[id] = b;
      while (_epubHeads.length > 2) _epubHeads.remove(_epubHeads.keys.first);
      return b;
    } finally {
      try {
        await Directory(path).delete(recursive: true);
      } on FileSystemException {}
    }
  } on Exception {
    return null; // The existing full parser provides the authoritative error.
  }
}

String? _loadedEpubPath(Book b) {
  for (final e in b.targets.entries) {
    if (e.key.$2.isEmpty && e.value.position == 0) return e.key.$1;
  }
  return null;
}

RowData? _savedSection(RowData record) {
  final loc = record['epubSectionPosition'];
  return loc is RowData &&
          loc['path'] is String &&
          loc['offset'] is int &&
          (loc['offset'] as int) >= 0 &&
          loc['quote'] is String
      ? loc
      : null;
}

Future<(bool, bool)> _canOfferEpubHeadAsync(
  String id,
  RowData m,
  RowData? jumpMark,
  _LocalBookStat sourceStat,
) async {
  if (m['type'] != 'epub' || jumpMark != null) return (false, false);
  if (_savedSection(m) != null) return (true, false);
  if (_opened.containsKey(id) || _opening.containsKey(id)) return (false, false);
  if ((m['pos'] ?? 0) != 0 || (m['marks'] as List?)?.isNotEmpty == true) {
    return (false, false);
  }
  if (sourceStat.size < _epubHeadMinBytes) return (false, false);
  final rev = sourceStat.revision;
  if (rev == null) return (true, true);
  final path = _performancePathForSource(
    id,
    'model-$epubSnapshotVersion',
    '',
    rev,
  );
  final exists = await File(path).exists();
  return (!exists, !exists);
}

/// Never treat a partial UTF-16 position as a canonical book offset.
int? verifiedEpubSectionOffset(
  Book full,
  Book? section,
  String? path,
  int offset,
) {
  if (section == null || offset < 0 || offset >= section.text.length) {
    return null;
  }
  final base = path == null ? 0 : full.targets[(path, '')]?.position;
  if (base == null || !full.text.startsWith(section.text, base)) return null;
  return base + offset;
}

void _recordCanonicalOpen(
  String id,
  RowData m,
  Book book, {
  int verifiedAnchor = 0,
}) {
  if (m['epubIndexPending'] == true) {
    m.remove('epubIndexPending');
    m['length'] = book.length;
  }
  if (m['type'] == 'epub') upgradeEpubAnchors(book, m);
  if (verifiedAnchor > 0 && (m['pos'] ?? 0) == 0) {
    m['pos'] = verifiedAnchor.clamp(0, book.length);
  }
  m['recent'] = DateTime.now().millisecondsSinceEpoch;
  m['hidden'] = false;
  _catalogRevision++;
  queueProgress();
}

class _EpubColdOpen extends StatefulWidget {
  const _EpubColdOpen(this.id, this.record);
  final String id;
  final RowData record;

  @override
  State<_EpubColdOpen> createState() => _EpubColdOpenState();
}

class _EpubColdOpenState extends State<_EpubColdOpen> {
  Book? _head, _full, _decoded;
  (Book, String, int, int)? _next;
  String? _error, _sectionPath;
  int _anchor = 0, _resumeAt = 0, _request = 0, _headToken = 0;
  bool _closed = false, _canonicalReady = false, _picking = false;
  final _previewPointers = <int>{};
  int _handoffAnchor = 0, _canonicalRevision = 0;
  bool _canonicalPainted = false;
  ChapterEntry? _pending;
  List<ChapterEntry> _catalog = const [];
  final _headShown = Completer<void>();
  final _chrome = ReaderChromeController(false);
  @override
  void dispose() {
    _closed = true;
    _head = null;
    _full = null;
    _decoded = null;
    _next = null;
    _catalog = const [];
    _chrome.close();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_closed) _chrome.sync();
    });
    unawaited(_open());
  }

  Future<void> _open() async {
    final id = widget.id, record = widget.record;
    final title = record['title'] as String;
    final saved = _savedSection(record);
    final path = saved?['path'] as String?;
    final sourceStat = await _statLocalBookAsync(id);
    if (!mounted || _closed) return;
    final head = path == null
        ? await _loadEpubHead(id, title)
        : await _loadEpubSection(id, title, path, source: sourceStat?.revision);
    if (!mounted || _closed) return;
    if (head != null) {
      final quote = saved?['quote'] as String?;
      final offset = saved?['offset'] as int? ?? 0;
      _resumeAt = quote == null
          ? 0
          : (uniqueQuotePosition(head.text, quote, offset) ?? 0);
      _anchor = _resumeAt;
      _sectionPath = path ?? _loadedEpubPath(head);
      _catalog = head.authoredNavigation;
      setState(() => _head = head);
    }
    try {
      // The reader signals its first real frame. There is no timed visual handoff.
      if (head != null) await _headShown.future;
      if (!mounted || _closed) return;
      _decoded = await loadBook(id, title, 'epub', sourceStat: sourceStat);
      if (!mounted || _closed) return;
      _maybeHandoff();
    } catch (e) {
      if (mounted && !_closed) {
        setState(
          () => _error = e is FormatException
              ? e.message
              : e is PlatformException
              ? (e.message ?? '书籍无法完整读取')
              : '书籍无法完整读取，请检查图书文件',
        );
      }
    }
  }

  void _saveSectionAnchor(int offset) {
    _anchor = offset;
    final head = _head, path = _sectionPath, record = widget.record;
    if (path == null ||
        head == null ||
        offset < 0 ||
        offset >= head.text.length ||
        !identical(books[widget.id], record)) {
      return;
    }
    // Keep the legacy absolute position untouched until canonical verification.
    final quote = head.text.substring(
      offset,
      min(head.text.length, offset + 96),
    );
    record['epubSectionPosition'] = {
      'path': path,
      'offset': offset,
      'quote': quote,
    };
    queueProgress();
  }

  Future<void> _pickChapter() async {
    if (_closed || _full != null || _picking || _catalog.isEmpty) return;
    _picking = true;
    final entries = _catalog;
    final rows = NavigationIndex([
      for (var i = 0; i < entries.length; i++)
        ChapterEntry(
          entries[i].label,
          entries[i].depth,
          entries[i].href == null ? null : i,
          href: entries[i].href,
          fragment: entries[i].fragment,
        ),
    ]);
    final active = entries.indexWhere((e) => e.href == _sectionPath);
    final picked = await _bookPanel<int>(
      context: context,
      builder: (ctx) => Container(
        height: MediaQuery.sizeOf(ctx).height * .77,
        decoration: _panelSurface(ctx),
        padding: EdgeInsets.fromLTRB(
          LeafSpacing.gutter,
          LeafSpacing.sm,
          LeafSpacing.gutter,
          MediaQuery.viewInsetsOf(ctx).bottom,
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text('目录', style: LeafTypography.sheetTitle),
                  ),
                  CupertinoButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('完成'),
                  ),
                ],
              ),
              Expanded(
                child: _ReaderToc(
                  index: rows,
                  offset: active,
                  open: (i) => Navigator.pop(ctx, i),
                  pageLabel: (_) => null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || _closed) return;
    _picking = false;
    if (picked == null) {
      _maybeHandoff();
      return;
    }
    final entry = entries[picked], path = entry.href!;
    final token = ++_request;
    setState(() {
      _pending = entry;
      _next = null;
      _error = null;
    });
    final section = path == _sectionPath
        ? _head
        : await _loadEpubSection(widget.id, widget.record['title'], path);
    if (!mounted || _closed || token != _request) return;
    final target = section?.targets[(path, entry.fragment ?? '')]?.position;
    if (section == null || target == null) {
      setState(() => _error = '暂不能独立打开该章节');
      if (_decoded != null) _maybeHandoff();
      return;
    }
    setState(() => _next = (section, path, target, token));
    // Keep the visible page until the target Reader confirms a rendered page.
  }

  void _maybeHandoff() {
    final full = _decoded;
    if (!mounted ||
        _closed ||
        _picking ||
        _previewPointers.isNotEmpty ||
        full == null ||
        _full != null) {
      return;
    }
    final record = widget.record;
    if (!identical(books[widget.id], record)) {
      setState(() => _error = '书库记录发生变化，请重新打开');
      return;
    }
    final pending = _pending;
    final href = pending?.href;
    if (pending != null &&
        _next != null &&
        (href == null ||
            full.targets[(href, pending.fragment ?? '')]?.position == null))
      return;
    final previous = _savedSection(record);
    final verified = pending != null && href != null
        ? full.targets[(href, pending.fragment ?? '')]?.position
        : verifiedEpubSectionOffset(full, _head, _sectionPath, _anchor) ??
              (previous == null
                  ? null
                  : uniqueQuotePosition(full.text, previous['quote'], -1));
    ++_request;
    _pending = null;
    _next = null;
    _recordCanonicalOpen(widget.id, record, full);
    if (verified != null) record['pos'] = verified;
    _epubHeads.remove(widget.id);
    setState(() {
      _handoffAnchor = _anchor;
      _full = full;
    });
  }

  void _endPreviewTouch(PointerEvent event) {
    if (!_previewPointers.remove(event.pointer) ||
        _previewPointers.isNotEmpty) {
      return;
    }
    // Let the active reader handle the release (including saving a bookmark)
    // before swapping it out, regardless of pointer callback order.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _closed) return;
      _maybeHandoff();
      _revealCanonical();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _revealCanonical() {
    final full = _full;
    if (!mounted ||
        _closed ||
        _canonicalReady ||
        !_canonicalPainted ||
        _previewPointers.isNotEmpty ||
        full == null) {
      return;
    }
    if (_handoffAnchor != _anchor) {
      final at = verifiedEpubSectionOffset(full, _head, _sectionPath, _anchor);
      _handoffAnchor = _anchor;
      if (at != null && widget.record['pos'] != at) {
        // A turn in the still-visible preview can advance while the first
        // canonical page paints. Warm the newly chosen anchor before swapping.
        widget.record['pos'] = at;
        setState(() {
          _canonicalPainted = false;
          _canonicalRevision++;
        });
        return;
      }
    }
    widget.record.remove('epubSectionPosition');
    queueProgress();
    setState(() {
      _canonicalReady = true;
      _head = null;
      _decoded = null;
      _next = null;
      _catalog = const [];
    });
  }

  @override
  Widget build(BuildContext context) {
    _chrome.viewport(context);
    final full = _full, head = _head;
    final paper = _readerPaper(
      settings,
      _appBrightness ?? CupertinoTheme.brightnessOf(context),
    );
    final note =
        _error ??
        (_pending != null
            ? '正在打开 ${directoryDisplayTitle(_pending!.label)}'
            : head == null
            ? '正在打开图书…'
            : null);
    final ink = bookReaderInk(paper);
    void close() {
      _closed = true;
      Navigator.pop(context);
    }

    final showingHead = head != null && !_canonicalReady;
    Widget stage(Book preview, int start, {int? token, bool incoming = false}) {
      return Positioned.fill(
        key: ValueKey((preview, start, token ?? 0)),
        child: IgnorePointer(
          ignoring: incoming,
          child: Listener(
            onPointerDown: (event) => _previewPointers.add(event.pointer),
            onPointerUp: _endPreviewTouch,
            onPointerCancel: _endPreviewTouch,
            child: ExcludeSemantics(
              excluding: incoming,
              child: Reader(
                widget.id,
                preview,
                previewOnly: true,
                sharedChrome: _chrome,
                onChromeChange: () {
                  if (mounted) setState(() {});
                },
                previewInitialOffset: start,
                previewSectionPath: incoming ? _next?.$2 : _sectionPath,
                onPreviewAnchor: (v) {
                  if (preview == _head && !incoming && _pending == null)
                    _saveSectionAnchor(v);
                },
                onPageReady: () {
                  if (incoming) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      final next = _next;
                      if (!mounted ||
                          _closed ||
                          next == null ||
                          next.$4 != token ||
                          token != _request)
                        return;
                      setState(() {
                        _head = next.$1;
                        _sectionPath = next.$2;
                        _resumeAt = next.$3;
                        _headToken = next.$4;
                        _pending = null;
                        _next = null;
                      });
                      _saveSectionAnchor(next.$3);
                      _maybeHandoff();
                    });
                  } else {
                    if (!_headShown.isCompleted) _headShown.complete();
                  }
                },
                onPreviewClose: close,
                onPreviewRenderError: () {
                  if (incoming) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted || _closed || _next?.$4 != token) return;
                      setState(() {
                        _next = null;
                        _error = '该章节无法单独排版';
                      });
                      _maybeHandoff();
                    });
                  } else if (!_headShown.isCompleted) {
                    _headShown.complete();
                  }
                },
              ),
            ),
          ),
        ),
      );
    }

    final next = _next;
    final canonicalRevision = _canonicalRevision;
    return PopScope(
      onPopInvokedWithResult: (popped, _) {
        if (popped) {
          _closed = true;
          _chrome.close();
        }
      },
      child: Stack(
        children: [
          if (full != null)
            Positioned.fill(
              key: const ValueKey('canonical-reader-stage'),
              child: IgnorePointer(
                ignoring: showingHead,
                child: ExcludeSemantics(
                  excluding: showingHead,
                  child: Reader(
                    widget.id,
                    full,
                    sharedChrome: _chrome,
                    key: ValueKey((full, canonicalRevision)),
                    onPageReady: () {
                      if (!showingHead) return;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!mounted || canonicalRevision != _canonicalRevision)
                          return;
                        _canonicalPainted = true;
                        _revealCanonical();
                      });
                    },
                  ),
                ),
              ),
            ),
          if (full == null && head == null)
            Positioned.fill(
              child: CupertinoPageScaffold(
                backgroundColor: paper,
                child: SafeArea(
                  child: Stack(
                    children: [
                      Positioned(
                        top: 0,
                        left: 4,
                        child: icon(
                          CupertinoIcons.xmark,
                          '返回书库',
                          close,
                          color: ink,
                        ),
                      ),
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            note ?? '正在打开图书…',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: ink),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (showingHead && next != null)
            stage(next.$1, next.$3, token: next.$4, incoming: true),
          if (showingHead) stage(head, _resumeAt, token: _headToken),
          if (_chrome.visible &&
              showingHead &&
              _full == null &&
              _catalog.isNotEmpty)
            Positioned(
              bottom: 0,
              left: 8,
              child: SafeArea(
                top: false,
                child: icon(
                  CupertinoIcons.list_bullet,
                  '目录',
                  _pickChapter,
                  color: ink,
                ),
              ),
            ),
          if (showingHead && note != null)
            Positioned(
              left: 58,
              right: 12,
              bottom: 0,
              child: SafeArea(
                top: false,
                minimum: const EdgeInsets.only(bottom: 10),
                child: IgnorePointer(
                  child: Center(
                    child: Text(
                      note,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: ink,
                        fontSize: 12,
                        backgroundColor: paper,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
