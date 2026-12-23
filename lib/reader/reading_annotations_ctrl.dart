part of '../main.dart';

extension _ReaderAnnotationsCtrl on _Reader {
  Future<void> mark(int action) async {
    final start = a, end = z;
    if (start == null || end == null || end <= start || savingMark) return;
    final quote = b.text.substring(start, end);
    final old =
        selected ??
        marks
            .whereType<RowData>()
            .where(
              (mark) =>
                  mark['a'] == start &&
                  mark['b'] == end &&
                  verifiedAnnotationOffset(b.text, mark) == start,
            )
            .firstOrNull;
    savingMark = true;
    try {
      if (action == -2) {
        await Clipboard.setData(ClipboardData(text: quote));
        leafSound.play(
          Cue.success,
          const SoundPlayOptions(emphasis: Emphasis.subtle),
        );
        if (mounted) _setState(clear);
        return;
      }
      var n = action;
      var note = old?['note'] as String? ?? '';
      if (n == -1) {
        leafSound.play(
          Cue.open,
          const SoundPlayOptions(emphasis: Emphasis.subtle),
        );
        tick(end: true);
        _setState(() => menu = true);
        String? edited;
        try {
          edited = await showGeneralDialog<String>(
            context: context,
            barrierDismissible: true,
            barrierLabel: '关闭笔记',
            barrierColor: const Color(0x18000000),
            transitionDuration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 160),
            transitionBuilder: (_, animation, __, child) =>
                FadeTransition(opacity: animation, child: child),
            pageBuilder: (_, __, ___) => ValueListenableBuilder(
              valueListenable: _paintedPaper,
              builder: (_, paper, _) => _ReaderNoteEditor(
                null,
                quote,
                note,
                (paper ?? _effectivePaper).computeLuminance() < .25,
                paper: paper ?? _effectivePaper,
              ),
            ),
          );
        } finally {
          menu = false;
          if (mounted) {
            begin();
            _setState(() {});
          }
        }
        if (!mounted || edited == null || (old == null && edited.isEmpty)) {
          if (mounted) {
            leafSound.play(
              Cue.close,
              const SoundPlayOptions(emphasis: Emphasis.subtle),
            );
          }
          return;
        }
        note = edited;
        n = old?['color'] as int? ?? 0;
      }
      if (n == -3 && old == null) return;
      final before = List.of(marks);
      _indexedMarks = null;
      if (old != null) marks.remove(old);
      if (n >= 0) {
        final now = DateTime.now();
        // A dynamic spread (selected) otherwise infers Map<dynamic,dynamic>.
        // The page painter accepts Map but the 0.1.33 annotation dashboard
        // intentionally enumerates RowData, so such a new row was invisible
        // until JSON decode normalized it on a later app restart.
        marks.add(<String, dynamic>{
          ...?old,
          ...annotationContext(b.text, start, end),
          'a': start,
          'b': end,
          'q': quote,
          'color': n,
          'note': note,
          'day': old?['day'] ?? dateKey(now),
          if (old == null) 'created': now.millisecondsSinceEpoch,
          'modified': now.millisecondsSinceEpoch,
        });
      }
      if (!persist()) {
        m['marks'] = before;
        leafSound.play(Cue.error);
        leafHaptics.play(LeafHapticIntent.actionFailed);
        return;
      }
      if (action == -3) {
        leafSound.play(
          Cue.close,
          const SoundPlayOptions(emphasis: Emphasis.subtle),
        );
        leafHaptics.play(LeafHapticIntent.deleteConfirm);
      } else {
        leafSound.play(
          Cue.select,
          const SoundPlayOptions(emphasis: Emphasis.subtle),
        );
        leafHaptics.play(
          action == -1
              ? LeafHapticIntent.noteAdd
              : LeafHapticIntent.highlightAdd,
        );
      }
      pendingMarkImage?.dispose();
      pendingMarkImage = cache[page]?.clone();
      heldDisplayList?.dispose();
      heldDisplayList = displayLists.remove(page);
      layout?.free(page);
      release();
      await reload();
    } finally {
      savingMark = false;
      _queuePaperRefresh();
    }
  }

  Future<void> _openAnnotationDashboard() async {
    tick(end: true);
    menu = true;
    var altered = false;
    final offset = await _bookPanel<int>(
      context: context,
      builder: (ctx) => ValueListenableBuilder(
        valueListenable: _paintedPaper,
        builder: (_, paper, _) => _ReaderAnnotations(
          navigation: b.navigation,
          resolveAnchor: (row) => verifiedAnnotationOffset(b.text, row),
          list: () => marks.whereType<RowData>(),
          darkPaper: (paper ?? _effectivePaper).computeLuminance() < .25,
          onOpen: (offset) => Navigator.pop(ctx, offset),
          change: (row, changed) {
            final i = marks.indexWhere((mark) => identical(mark, row));
            if (i < 0) return false;
            final before = marks;
            final next = List<dynamic>.of(before);
            if (changed == null) {
              next.removeAt(i);
            } else {
              next[i] = changed;
            }
            m['marks'] = next;
            if (!persist()) {
              m['marks'] = before;
              return false;
            }
            altered = true;
            _indexedMarks = null;
            return true;
          },
        ),
      ),
    );
    menu = false;
    if (!mounted || exiting) return;
    if (altered) {
      pendingMarkImage?.dispose();
      pendingMarkImage = cache[page]?.clone();
      heldDisplayList?.dispose();
      heldDisplayList = displayLists.remove(page);
      layout?.free(page);
      release();
    }
    if (offset != null) {
      if (_annotationPeek == null) sourceStack.clear();
      await reload(pos: offset, peek: true);
    } else if (altered) {
      await reload();
    } else if (layout != null) {
      begin();
      _scheduleFrames(layout!, page, epoch);
    }
  }


  // A preview must have a verified resource path; never save its local
  // position as a whole-book offset or to its temporary display record.
  RowData? get _bookmarkRecord {
    if (widget.previewOnly &&
        (widget.previewSectionPath == null ||
            b.targets[(widget.previewSectionPath!, '')]?.position == null))
      return null;
    final record = books[widget.id];
    return record is RowData ? record : null;
  }

  bool get _canBookmark =>
      _bookmarkRecord != null &&
      foreground &&
      idle &&
      a == null &&
      _pdfSelection == null &&
      layout != null &&
      layout!.isSealed(page) &&
      error == null;

  int get _bookmarkOffset {
    final l = layout;
    if (l == null || !l.isSealed(page)) return _visibleOffset;
    return _scrollMode ? _visibleOffset : l.starts[page];
  }

  double get _bookmarkTop => _bookmarkHeaderTop;

  List<Map> _onPageBookmarks([int? index, Layout? targetLayout]) {
    final l = targetLayout ?? layout;
    final i = index ?? page;
    final record = _bookmarkRecord;
    if (record == null || l == null || !l.isSealed(i)) return const [];
    final rows = ReaderBookmark.rows(record);
    if (!identical(rows, _bookmarkIndexSource)) {
      _bookmarkIndexSource = rows;
      _bookmarkIndex = [];
      for (final row in rows.whereType<Map>()) {
        final at = ReaderBookmark.resolve(b, widget.id, row);
        if (at != null) _bookmarkIndex.add((at, row));
      }
      _bookmarkIndex.sort((a, b) => a.$1.compareTo(b.$1));
    }
    final start = l.starts[i], end = max(start + 1, l.end(i));
    var lo = 0, hi = _bookmarkIndex.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_bookmarkIndex[mid].$1 < start) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final result = <Map>[];
    while (lo < _bookmarkIndex.length && _bookmarkIndex[lo].$1 < end) {
      result.add(_bookmarkIndex[lo++].$2);
    }
    return result;
  }

  bool _storeBookmarks(List<dynamic> next) {
    final record = _bookmarkRecord;
    if (record == null) return false;
    final had = record.containsKey('bookmarks');
    final before = record['bookmarks'];
    record['bookmarks'] = next;
    if (!persist()) {
      if (had) {
        record['bookmarks'] = before;
      } else {
        record.remove('bookmarks');
      }
      leafSound.play(Cue.error);
      leafHaptics.play(LeafHapticIntent.actionFailed);
      if (mounted) unawaited(message(context, '书签保存失败，请重试。'));
      return false;
    }
    final l = layout;
    if (l != null) _dropStaleBookmarkTextures(l);
    if (mounted) {
      _setState(() {});
      if (l != null && idle) _scheduleFrames(l, page, epoch);
    }
    return true;
  }

  bool _removeBookmarks(Set<Object> selected) {
    final record = _bookmarkRecord;
    if (record == null) return false;
    final current = ReaderBookmark.rows(record);
    final next = ReaderBookmark.remove(current, selected);
    return next.length != current.length && _storeBookmarks(next);
  }

  bool _toggleBookmark() {
    final record = _bookmarkRecord;
    if (record == null || !_canBookmark) return false;
    final existing = _onPageBookmarks();
    if (existing.isNotEmpty) {
      // A reflow can put several saved anchors on the same visible page.
      // Clear only those anchors so the page's saved state really toggles.
      final removed = _removeBookmarks(existing.toSet());
      if (removed) {
        leafSound.play(
          Cue.toggle,
          const SoundPlayOptions(
            emphasis: Emphasis.subtle,
            direction: Direction.back,
          ),
        );
        leafHaptics.play(LeafHapticIntent.bookmarkRemove);
      }
      return removed;
    }
    final rows = ReaderBookmark.rows(record);
    if (rows.length >= 10000) {
      leafSound.play(Cue.warning, const SoundPlayOptions(emphasis: Emphasis.subtle));
      leafHaptics.play(LeafHapticIntent.riskWarning);
      unawaited(message(context, '书签已达上限，请先移除不需要的书签。'));
      return false;
    }
    final mark = ReaderBookmark.capture(
      b,
      widget.id,
      _bookmarkOffset,
      DateTime.now(),
      requiredSection: widget.previewOnly ? widget.previewSectionPath : null,
    );
    if (mark == null) return false;
    final next = ReaderBookmark.insert(rows, mark);
    if (identical(rows, next)) return false;
    final saved = _storeBookmarks(next);
    if (saved) {
      leafSound.play(
        Cue.toggle,
        const SoundPlayOptions(
          emphasis: Emphasis.subtle,
          direction: Direction.forward,
        ),
      );
      leafHaptics.play(LeafHapticIntent.bookmarkAdd);
    }
    return saved;
  }
}
