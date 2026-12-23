part of '../main.dart';

extension _ReaderFolio on _Reader {
  void _saveFolioCheckpoint(Layout? target, {bool force = false}) {
    if (widget.previewOnly ||
        target == null ||
        target.complete ||
        target.windowed)
      return;
    final count = target.folioCheckpointLength;
    if (count <= _checkpointScheduled ||
        (!force &&
            (count - _checkpointScheduled < 32 ||
                _checkpointClock.elapsedMilliseconds < 1200)))
      return;
    final path = _checkpointPath, source = _checkpointSource;
    if (path == null || source == null) return;
    if (_scheduleFolioCheckpoint(widget.id, target, path, source)) {
      _checkpointScheduled = count;
      _checkpointClock.reset();
    }
  }

  bool get _canIndexFolios =>
      mounted &&
      !exiting &&
      foreground &&
      phase == Motion.idle &&
      !loading &&
      !_paperPaintBusy &&
      a == null &&
      _pdfSelection == null &&
      (!menu || _folioPanel);

  void _bindFolios(Layout l) {
    if (identical(l, _folioDisplay)) return;
    _folioDisplay = l;
    final key = _layoutGeometryKey(l);
    if (_folioKey == key) return;
    _folioKey = key;
    _folioCursor?.discardMeasuredPainters();
    _folioCursor = null;
    _diskFolios = null;
    _triedFolioCache = false;
    _checkpointScheduled = 0;
    _checkpointPath = _checkpointSource = null;
    debugResumedFolioPages = 0;
    _checkpointClock.reset();
    final hot = _hotFolioTable;
    if (hot != null && hot.$1.target == null) {
      _hotFolioTable = null;
    } else if (!widget.previewOnly &&
        hot != null &&
        identical(hot.$1.target, l.book) &&
        hot.$2 == key) {
      _diskFolios = hot.$3;
      _triedFolioCache = true;
    }
  }

  List<int>? _finishedFolios(Layout l) => !l.windowed && l.complete
      ? l.starts
      : !identical(l, _folioDisplay)
      ? null
      : _diskFolios ??
            (_folioCursor?.complete == true ? _folioCursor!.starts : null);

  int? _folioAt(Layout l, int offset) {
    final all = _finishedFolios(l);
    if (all != null) return b.pageAt(all, offset);
    if (!l.windowed && l.canShowOffset(offset))
      return b.pageAt(l.starts, offset);
    final cursor = identical(l, _folioDisplay) ? _folioCursor : null;
    return cursor?.canShowOffset(offset) == true
        ? b.pageAt(cursor!.starts, offset)
        : null;
  }

  String _pageFolio(Layout l, int i) {
    final index = _folioAt(l, l.starts[i]);
    if (index == null) return '页码计算中';
    final total = _finishedFolios(l)?.length;
    return total == null ? '${index + 1}' : '${index + 1} / $total';
  }

  String? _chapterFolio(Layout l, int offset) {
    final index = _folioAt(l, offset);
    return index == null ? null : '${index + 1}';
  }

  void warm(Layout l) {
    if ((widget.previewOnly && widget.previewSectionPath == null) ||
        exiting ||
        layout != l ||
        warming != null)
      return;
    _bindFolios(l);
    // Repeated page changes must not continually postpone a waiting job.
    if (_scheduledFolioLayout == l && (warmTimer?.isActive ?? false)) return;
    warmTimer?.cancel();
    if (!l.windowed && l.complete) {
      if (!widget.previewOnly) {
        _rememberHotFolios(l, l.starts);
        _scheduleFolioStarts(widget.id, l, source: _resolvedBookSource);
      }
      if (_canScheduleExactLayout(l)) {
        l._exactLayoutState = _ExactLayoutState.queued;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || exiting || layout != l || !foreground) {
            if (l._exactLayoutState == _ExactLayoutState.queued) {
              l._exactLayoutState = _ExactLayoutState.cancelled;
            }
            return;
          }
          // Completed layout geometry is immutable across ordinary page turns;
          // bind lifetime to the layout instance rather than page-turn epoch.
          _scheduleExactLayout(
            widget.id,
            l,
            () => mounted && !exiting && layout == l && foreground,
            section: widget.previewSectionPath,
            source: _resolvedBookSource,
            alreadyQueued: true,
          );
        });
      }
      return;
    }
    if (widget.previewOnly && (l.windowed || _scrollMode)) return;
    if (_finishedFolios(l) != null) return;
    _scheduledFolioLayout = l;
    warmTimer = Timer(const Duration(milliseconds: 80), () async {
      _scheduledFolioLayout = null;
      if (!mounted || exiting || layout != l || !foreground) return;
      if (!_canIndexFolios) {
        warm(l);
        return;
      }
      warming = l;
      final generation = epoch;
      final geometry = _folioKey;
      bool current() =>
          mounted &&
          !exiting &&
          layout == l &&
          epoch == generation &&
          _folioKey == geometry;
      void notify() {
        if (!current()) return;
        _folioChanges.value++;
        if (_refreshPaperFolios(l)) _scheduleFrames(l, page, epoch);
      }

      try {
        if (!widget.previewOnly && !_triedFolioCache && _diskFolios == null) {
          final source =
              _resolvedBookSource ?? await _sourceRevisionAsync(widget.id);
          if (!current()) return;
          _resolvedBookSource = source;
          final path = source == null
              ? null
              : _performancePathForSource(
                  widget.id,
                  'folios-1',
                  _layoutGeometryKey(l),
                  source,
                );
          final prefixPath = source == null
              ? null
              : _folioCheckpointPath(widget.id, l, source);
          if (path != null) {
            _checkpointPath = prefixPath;
            _checkpointSource = source;
            final loaded = await compute((args) {
              final full = _decodeFolioStarts(
                PerformanceCacheEnvelope.open(args.$1, _maxFolioBytes),
                args.$3,
              );
              final checkpoint = full != null || args.$2 == null
                  ? null
                  : FolioCheckpoint.decode(
                      PerformanceCacheEnvelope.open(args.$2!, _maxFolioBytes),
                      args.$3,
                    );
              return (full, checkpoint);
            }, (path, prefixPath, b.length));
            if (!current()) return;
            _diskFolios = loaded.$1;
            final checkpoint = loaded.$2;
            if (_diskFolios != null) {
              _rememberHotFolios(l, _diskFolios!);
              notify();
            } else if (checkpoint != null &&
                checkpoint.validFor(b) &&
                (l.windowed || checkpoint.starts.length > l.starts.length)) {
              _folioCursor = Layout.folios(
                b,
                l.size,
                Map.of(l.style),
                checkpoint: checkpoint,
              );
              _checkpointScheduled = checkpoint.starts.length;
              debugResumedFolioPages = checkpoint.starts.length;
              notify();
            }
          }
          _triedFolioCache = true;
        }
        final separate = l.windowed || _scrollMode || _folioCursor != null;
        if (!current() || _finishedFolios(l) != null) return;
        final target = separate
            ? (_folioCursor ??= Layout.folios(b, l.size, Map.of(l.style)))
            : l;
        target.foregroundBudgetMicros = l.foregroundBudgetMicros;
        _activeFolioWork = target;
        try {
          await target.build(
            () => current() && _canIndexFolios,
            background: true,
            onProgress: () {
              notify();
              if (current()) _saveFolioCheckpoint(target);
            },
          );
        } finally {
          if (identical(_activeFolioWork, target)) _activeFolioWork = null;
          if (separate && target.complete) target.discardMeasuredPainters();
        }
        if (target.complete && !widget.previewOnly) {
          _rememberHotFolios(target, target.starts);
          _scheduleFolioStarts(widget.id, target);
        } else if (current()) {
          _saveFolioCheckpoint(target);
        }
      } finally {
        if (warming == l) warming = null;
        if (mounted && !exiting && foreground && layout != null) {
          if (layout != l || _finishedFolios(l) == null || l.complete) {
            warm(layout!);
          }
        }
      }
    });
  }
}
