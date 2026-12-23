part of '../main.dart';

extension _ReaderLifecycle on _Reader {
  void tick({bool end = false, bool interaction = false}) {
    if (widget.previewOnly) return;
    if (session != null) {
      final tail = session!.events;
      final oldLength = tail.length;
      final oldMs = tail.isEmpty ? null : (tail.last as Map)['ms'];
      session!.pulse(watch.elapsedMilliseconds, interaction: interaction);
      final touched = <RowData>[
        if (oldLength > 0 && (tail[oldLength - 1] as Map)['ms'] != oldMs)
          Map<String, dynamic>.from(tail[oldLength - 1] as Map),
        for (int n = oldLength; n < tail.length; n++)
          Map<String, dynamic>.from(tail[n] as Map),
      ];
      if (touched.isNotEmpty) {
        _noteHistoryChanges(touched);
        queueProgress();
      }
      // Retain only the current pulse tail for contiguous absolute-ms extension.
      if (tail.length > 1) tail.removeRange(0, tail.length - 1);
    }
    if (end) {
      watch.stop();
      session = null;
    }
  }

  void begin() {
    if (widget.previewOnly) return;
    if (session != null ||
        exiting ||
        loading ||
        !foreground ||
        _annotationPeek != null ||
        menu ||
        layout == null ||
        !mounted ||
        error != null)
      return;
    final now = DateTime.now();
    session = Session(
      <dynamic>[],
      widget.id,
      layout!.starts[page],
      layout!.end(page),
      now,
      '${now.microsecondsSinceEpoch}-$_sessionNonce-${_sessionSequence++}',
    );
    watch
      ..reset()
      ..start();
  }

  void reset() {
    _stopSelectionScroll();
    _cancelSelectionCurlTimer();
    _bookmarkPullKey.currentState?.cancelPreview();
    anim.stop();
    phase = Motion.idle;
    _request++;
    _gesturePreparing = false;
    _releasedTurn = null;
    _turnTextures = false;
    anim.value = 0;
    delta = 0;
    tilt = 0;
    if (mounted) _setState(() {});
  }

  void clear() {
    _pdfSelection = null;
    _pdfStart = null;
    _pdfEnd = null;
    _pdfSelectionTicket++;
    _stopSelectionScroll();
    _cancelSelectionCurlTimer();
    _selectionCurlFinger = null;
    if (_selectionCurlOwner != null) {
      _selectionCurlOwner = null;
      if (phase != Motion.idle) reset();
    }
    _selectionCrossedLeaf = false;
    _selectionPage = null;
    rangeDrag = null;
    handlePointer = null;
    a = null;
    z = null;
    selected = null;
    annotationMenu = _AnnotationMenu.actions;
  }

  void release() {
    for (final entry in cache.values) {
      entry.dispose();
    }
    for (final index in displayLists.keys) {
      layout?.free(index);
    }
    cache.clear();
    for (final picture in displayLists.values) {
      picture.dispose();
    }
    displayLists.clear();
    for (final picture in _bodyPictures.values) {
      picture.dispose();
    }
    _bodyPictures.clear();
  }

  void _beginExit() {
    if (exiting) return;
    exiting = true;
    if (widget.sharedChrome == null) chrome.close();
    _cancelSelectionCurlTimer();
    _stopSelectionScroll();
    anim.stop();
    trace.Timeline.instantSync('Lanjian.reader.pop-accepted');
    epoch++;
    ticker?.cancel();
    warmTimer?.cancel();
    _saveFolioCheckpoint(_folioCursor ?? layout, force: true);
    _activeFolioWork?._cancelFolioWait();
    _prefetchTimer?.cancel();
    tick(end: true);
    readingStateWriter.expedite();
    // Retain the last drawn page through the reverse transition. Any late
    // render returns with the previous epoch and is discarded.
  }

  Future<void> reload({
    int? pos,
    bool reflow = false,
    bool? peek,
    bool retainSelection = false,
  }) async {
    if (!mounted || exiting) return;
    tick(end: true);
    reset();
    if (!retainSelection) clear();
    final token = ++epoch;
    final temporary = peek ?? (_annotationPeek != null);
    final requested = (pos ?? _visibleOffset).clamp(0, b.length);
    final old = layout;
    _setState(() {
      loading =
          reflow ||
          old == null ||
          !displayLists.containsKey(b.pageAt(old.starts, requested));
      error = null;
    });
    try {
      final requireCanonical = settings['mode'] == 2;
      if (reflow || old == null || (requireCanonical && old.windowed)) {
        release();
        old?.discardMeasuredPainters();
        layout = takeReaderLayout(
          b,
          measured!,
          Map.of(settings)
            ..['paper'] = _readerPaperIndex(
              settings,
              _appBrightness ?? _appearanceBrightness,
            ),
        );
      }
      var l = layout!;
      final hz = View.of(context).display.refreshRate;
      final frameBudget = hz.isFinite && hz > 0
          ? (1000000 / hz * .20).round().clamp(900, 3500)
          : 2800;
      if ((!widget.previewOnly || widget.previewSectionPath != null) &&
          !l.windowed &&
          !l.complete &&
          l._cursor == null &&
          l.book.pdf == 0) {
        final source = await _sourceRevisionAsync(widget.id);
        if (!mounted || token != epoch) return;
        _resolvedBookSource = source;
        final path = source == null
            ? null
            : _layoutPathForSource(
                widget.id,
                l,
                source,
                section: widget.previewSectionPath,
              );
        if (path != null) {
          final status = await ExactLayoutIndex.loadFromDisk(
            l,
            path,
            () => mounted && !exiting && token == epoch && layout == l,
          );
          if (!mounted || token != epoch) return;
          if (status == ExactLayoutLoadStatus.missing) {
            l._exactLayoutDiskCheckedMissing = true;
          } else if (status == ExactLayoutLoadStatus.corrupt) {
            l._exactLayoutDiskCheckedMissing = true;
            if (!_cacheWrites.contains(path)) {
              try {
                await File(path).delete();
              } on FileSystemException {}
              if (!mounted || token != epoch) return;
            }
          }
        }
      }
      if (!requireCanonical && !l.canShowOffset(requested) && b.pdf == 0) {
        final block = Layout.chapterBlockAt(b, requested);
        final boundary = block == 0 ? 0 : b.blocks[block].start;
        // Nearby jumps still use the canonical in-progress cursor. Far jumps
        // skip chapters whose geometry would not affect the target.
        if (requested < l.baseOffset ||
            (block != 0 && boundary - l.starts.last >= 16384)) {
          final snap = displayLists.remove(page);
          if (snap != null) {
            heldDisplayList?.dispose();
            heldDisplayList = snap;
            l.free(page);
          }
          release();
          l.discardMeasuredPainters();
          l = layout = block == 0
              ? Layout(b, measured!, Map.of(l.style))
              : Layout._fromBlock(b, measured!, Map.of(l.style), block);
        }
      }
      l.foregroundBudgetMicros = frameBudget;
      _bindFolios(l);
      await l.prepare(requested, 0, () => mounted && token == epoch);
      if (!mounted || token != epoch) return;
      final target = b.pageAt(l.starts, requested);
      if (!l.isSealed(target)) return;
      await render(l, target, token);
      if (!mounted || token != epoch) return;
      final stale = pendingMarkImage, stalePicture = heldDisplayList;
      _bindScroll(l, target, requested);
      _setState(() {
        page = target;
        _annotationPeek = temporary ? requested : null;
        if (!temporary) m['pos'] = requested;
        loading = false;
        pendingMarkImage = null;
        heldDisplayList = null;
      });
      _pruneFrames(l);
      if (stalePicture != null || stale != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          stalePicture?.dispose();
          stale?.dispose();
        });
      }
      widget.onPageReady?.call();
      _paintedPaper.value = l.paper;
      begin();
      if (!temporary) {
        if (widget.previewOnly) {
          widget.onPreviewAnchor?.call(requested);
        } else {
          rememberQuote();
          queueProgress();
        }
      }
      warm(l);
      _scheduleFrames(l, target, token);
    } catch (_) {
      if (mounted && token == epoch) {
        _setState(() {
          loading = false;
          if (!displayLists.containsKey(page) || reflow) error = '当前页面无法显示';
        });
        widget.onPreviewRenderError?.call();
        begin();
      }
    }
  }

  void rememberQuote() {
    if (widget.previewOnly) return;
    final reached = (m['pos'] as int? ?? 0).clamp(0, b.length);
    if (m['furthest'] is! int || reached > (m['furthest'] as int)) {
      m['furthest'] = reached;
    }
    if (b.pdf > 0) return;
    var offset = (m['pos'] as int? ?? 0).clamp(0, b.text.length);
    if (offset == b.text.length) return;
    // Starting/ending boundaries stay on valid Unicode code points.
    if (b.text.codeUnitAt(offset) & 0xfc00 == 0xdc00 && offset > 0) offset--;
    var end = min(b.text.length, offset + 56);
    if (end < b.text.length && b.text.codeUnitAt(end) & 0xfc00 == 0xdc00) end--;
    m['posQuote'] = b.text.substring(offset, end);
  }
}
