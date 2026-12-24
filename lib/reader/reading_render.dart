part of '../main.dart';

extension _ReaderRender on _Reader {
  Future<Uint8List?> imageBytes(Block b) async {
    final stored = b.image;
    if (stored != null) return stored;
    final path = b.imagePath;
    if (path == null) return null;
    final cached = resourceCache.remove(path);
    if (cached != null) {
      resourceCache[path] = cached;
      return cached;
    }
    if (exiting) return null;
    final bytes = await _resourceReads.putIfAbsent(
      path,
      () => readBookResource(widget.id, path).whenComplete(() {
        _resourceReads.remove(path);
      }),
    );
    if (bytes == null) return null;
    const maxBytes = 12 * 1024 * 1024;
    if (bytes.lengthInBytes <= maxBytes &&
        mounted &&
        !exiting &&
        !resourceCache.containsKey(path)) {
      while (resourceCache.isNotEmpty &&
          (resourceCache.length >= 12 ||
              resourceBytes + bytes.lengthInBytes > maxBytes)) {
        resourceBytes -= resourceCache
            .remove(resourceCache.keys.first)!
            .lengthInBytes;
      }
      final old = resourceCache.remove(path);
      if (old != null) resourceBytes -= old.lengthInBytes;
      resourceCache[path] = bytes;
      resourceBytes += bytes.lengthInBytes;
    }
    return bytes;
  }

  Color get _effectivePaper =>
      _readerPaper(settings, _appBrightness ?? _appearanceBrightness);

  bool get _canPaintPaper =>
      mounted &&
      foreground &&
      !exiting &&
      !loading &&
      !_paperPaintBusy &&
      (!savingMark || menu) &&
      phase == Motion.idle;

  void _queuePaperRefresh({bool readPlatform = false}) {
    if (!mounted || exiting) return;
    if (readPlatform) {
      _appearanceBrightness =
          CupertinoTheme.of(context).brightness ??
          WidgetsBinding.instance.platformDispatcher.platformBrightness;
    }
    if (_paperQueued) return;
    _paperQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _paperQueued = false;
      if (_canPaintPaper) unawaited(_repaintForPaper());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }


  /// Repaint in-place. No navigation, clear-selection or pagination restart.
  /// Keep the old composited page until the replacement picture is ready.
  Future<void> _repaintForPaper() async {
    final current = layout;
    if (!_canPaintPaper || current == null || current.paper == _effectivePaper)
      return;
    final target = page;
    if (!current.isSealed(target)) return;
    final oldIndex = current.style['paper'];
    final previewPages = <int>[];
    if (_scrollMode) {
      final bottom = _scrollHit(current, Offset(0, current.size.height)).$1;
      for (var i = target + 1; i <= bottom; i++) {
        if (!current.isSealed(i)) continue;
        final ghost = displayLists.remove(i);
        if (ghost == null) continue;
        _paperGhosts[i] = ghost;
        previewPages.add(i);
        current.free(i);
      }
    }
    final oldPicture = displayLists.remove(target);
    final oldHeld = heldDisplayList;
    final token = ++epoch;
    _paperPaintBusy = true;
    _paperTransitionFrom = current.paper;
    _prefetchTimer?.cancel();
    warmTimer?.cancel();
    heldDisplayList = oldPicture ?? oldHeld;
    // Existing selection ranges and page coordinate data remain untouched.
    current.free(target);
    release();
    current.discardMeasuredPainters();
    current.style['paper'] = _readerPaperIndex(
      settings,
      _appBrightness ?? _appearanceBrightness,
    );
    var success = false;
    try {
      await render(current, target, token);
      for (final i in previewPages) {
        if (!mounted || exiting || epoch != token) break;
        await render(current, i, token);
      }
      if (mounted && !exiting && epoch == token && layout == current) {
        success =
            displayLists.containsKey(target) &&
            previewPages.every(displayLists.containsKey);
      }
    } catch (_) {
      // Retain the last valid picture and exact geometry on a paint failure.
    } finally {
      if (mounted && !exiting && epoch == token && layout == current) {
        final stale = heldDisplayList;
        final staleGhosts = Map<int, ui.Picture>.of(_paperGhosts);
        final unused = <ui.Picture>[];
        _paperGhosts.clear();
        _setState(() {
          _paperPaintBusy = false;
          _paperTransitionFrom = null;
          heldDisplayList = null;
          if (!success) {
            current.style['paper'] = oldIndex;
            current.discardMeasuredPainters();
            for (final i in [target, ...previewPages]) {
              final incomplete = displayLists.remove(i);
              if (incomplete != null) unused.add(incomplete);
              current.free(i);
            }
            if (stale != null) displayLists[target] = stale;
            displayLists.addAll(staleGhosts);
          } else {
            if (stale != null) unused.add(stale);
            unused.addAll(staleGhosts.values);
          }
        });
        if (success) _paintedPaper.value = current.paper;
        if (oldHeld != null && oldHeld != stale) unused.add(oldHeld);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          for (final picture in unused) {
            picture.dispose();
          }
        });
        if (success) {
          warm(current);
          _scheduleFrames(current, target, token);
        }
      } else if (!exiting) {
        final stale = _paperGhosts.values.toList();
        _paperGhosts.clear();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          for (final picture in stale) {
            picture.dispose();
          }
        });
        _paperPaintBusy = false;
        _paperTransitionFrom = null;
        _queuePaperRefresh();
      }
    }
  }

  Future<ui.Image> decode(Uint8List bytes, int width) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        final w = descriptor.width, h = descriptor.height;
        if (w < 1 || h < 1 || w > 24000 || h > 24000 || w * h > 64000000) {
          throw const FormatException('插图原始像素尺寸过大');
        }
        final factor = min(1.0, min(width / w, 2800 / h));
        final codec = await descriptor.instantiateCodec(
          targetWidth: max(1, (w * factor).round()),
          targetHeight: max(1, (h * factor).round()),
        );
        try {
          return (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }

  Future<void> render(Layout l, int i, int token) {
    final key = (token, i);
    return rendering.putIfAbsent(
      key,
      () => _render(l, i, token).whenComplete(() {
        rendering.remove(key);
      }),
    );
  }

  Future<void> _render(Layout l, int i, int token) async {
    if (!l.isSealed(i) || displayLists.containsKey(i) || token != epoch) return;
    final s = l.size, rec = ui.PictureRecorder(), c = Canvas(rec);
    final w = (s.width * dpr).round(), h = (s.height * dpr).round();
    final folio = widget.previewOnly ? null : _pageFolio(l, i);
    final provisionalFolio = folio != null && _finishedFolios(l) == null;
    try {
      c.scale(w / s.width, h / s.height);
      c.drawColor(l.paper, BlendMode.src);
      void text(String label, double top, double maxWidth) =>
          _paintPaperLabel(c, s, label, l.folioInk, top, maxWidth);

      final rawTitle = m['title'] as String? ?? b.title;
      final header = rawTitle
          .replaceFirst(RegExp(r'([（(][^()（）]+[）)]\s*)+$'), '')
          .trim();
      text(header.isEmpty ? rawTitle : header, 12, max(48.0, s.width - 184));
      if (folio != null && !provisionalFolio) {
        text(folio, s.height - 30, s.width);
      }
      Future<void> image(Uint8List data, Rect box) async {
        ui.Image? img;
        try {
          final targetW = max(1, (box.width * dpr).round());
          img = await decode(data, min(w, targetW));
          if (!mounted || token != epoch) return;
          paintImage(canvas: c, rect: box, image: img, fit: BoxFit.contain);
        } catch (_) {
          if (b.pdf > 0) rethrow;
          text('图像无法显示', box.center.dy, box.width);
        } finally {
          img?.dispose();
        }
      }

      if (b.pdf > 0) {
        final box = Rect.fromLTWH(0, 36, s.width, s.height - 74);
        Future<void> paintPage({required bool fallback}) async {
          final bytes = await bridge.invokeMethod<Uint8List>('pdf', {
            'id': widget.id,
            'page': i,
            if (!fallback) 'width': w,
            if (!fallback) 'height': max(1, (box.height * dpr).round()),
          });
          if (!mounted || token != epoch) return;
          if (bytes == null || bytes.isEmpty) {
            throw const FormatException('PDF 页面未返回图像');
          }
          await image(bytes, box);
        }

        try {
          await paintPage(fallback: false);
        } on Exception {
          // Retry once at the platform default size. Never cache a failed page.
          if (!mounted || token != epoch) return;
          await paintPage(fallback: true);
        }
      }
      for (final p in l.pages[i]) {
        if (!mounted || token != epoch) {
          return;
        }
        if (l.hasImage(p.block)) {
          try {
            final bytes = await imageBytes(p.block);
            if (!mounted || token != epoch) return;
            if (bytes == null) {
              text('插图不可用', l.area(p).center.dy, l.area(p).width);
            } else {
              await image(bytes, l.area(p));
            }
          } catch (_) {
            text('插图无法载入', l.area(p).center.dy, l.area(p).width);
          }
          continue;
        }
      }
      if (!mounted || token != epoch) {
        return;
      }
      // Acquire text leases only after all asynchronous image work has
      // finished. A superseded render must not attach painters after a
      // page/window was released or the paper style was changed.
      for (final p in l.pages[i]) {
        l.preparePiecePainter(p);
      }
      for (final mark in _marksForPage.overlap(l.starts[i], l.end(i), b.text)) {
        final int x = mark['a'], y = mark['b'];
        final int n = mark['color'];
        final rects = l.rects(i, x, y, fullLine: n >= 0 && n < inks.length);
        for (final r in rects) {
          if (n == 5) {
            c.drawLine(
              r.bottomLeft.translate(0, -1),
              r.bottomRight.translate(0, -1),
              Paint()
                ..color = LeafReaderSemanticTokens.underlineFor(l.paper)
                ..strokeCap = StrokeCap.round
                ..strokeWidth = 1.9,
            );
          } else if (n >= 0 && n < inks.length) {
            c.drawRRect(
              readerHighlightShape(r),
              Paint()..color = markerOn(n, l.paper),
            );
          }
        }
        if (rects.isNotEmpty && mark['note'] != '')
          c.drawCircle(
            Offset(s.width - 10, rects.first.center.dy),
            3,
            Paint()..color = accent,
          );
      }
      for (final p in l.pages[i]) {
        if (p.tp != null) {
          c.save();
          c.clipRect(l.area(p));
          p.tp!.paint(c, l.origin(p));
          c.restore();
        }
      }
      // Keep the drawing commands as the stable idle page. When the folio is
      // still provisional, retain the clean body picture separately so folio
      // updates never nest pictures or overdraw erase rects.
      if (provisionalFolio) {
        final body = rec.endRecording();
        final composed = _composePageWithFolio(body, l, folio, w, h);
        final oldBody = _bodyPictures.remove(i);
        _bodyPictures[i] = body;
        if (oldBody != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) => oldBody.dispose());
        }
        _pictureFolios[composed] = folio;
        displayLists[i] = composed;
      } else {
        final paper = rec.endRecording();
        if (folio != null) _pictureFolios[paper] = folio;
        displayLists[i] = paper;
      }
    } finally {
      if (rec.isRecording) rec.endRecording().dispose();
      if (epoch == token && !displayLists.containsKey(i)) l.free(i);
    }
  }

  ui.Picture _composePageWithFolio(
    ui.Picture body,
    Layout l,
    String folio,
    int w,
    int h,
  ) {
    final s = l.size;
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    canvas.drawPicture(body);
    canvas.scale(w / s.width, h / s.height);
    _paintPaperLabel(canvas, s, folio, l.folioInk, s.height - 30, s.width);
    return rec.endRecording();
  }

  bool _refreshPaperFolios(Layout l) {
    if (!mounted ||
        !idle ||
        anim.value != 0 ||
        widget.previewOnly ||
        layout != l ||
        _scrollMode)
      return false;
    final size = l.size;
    if (size.isEmpty || displayLists.isEmpty) return false;
    final w = (size.width * dpr).round(), h = (size.height * dpr).round();
    final foliosFinal = _finishedFolios(l) != null;
    final obsoletePaper = <ui.Picture>[];
    final obsoleteTextures = <ui.Image>[];
    for (final i in displayLists.keys.toList()) {
      final previous = displayLists[i]!;
      final displayed = _pictureFolios[previous];
      if (displayed == null || !l.isSealed(i)) continue;
      final next = _pageFolio(l, i);
      if (next == displayed) {
        if (foliosFinal) {
          final doneBody = _bodyPictures.remove(i);
          if (doneBody != null) obsoletePaper.add(doneBody);
        }
        continue;
      }
      final body = _bodyPictures[i];
      final ui.Picture updated;
      if (body != null) {
        updated = _composePageWithFolio(body, l, next, w, h);
        if (foliosFinal) {
          _bodyPictures.remove(i);
          obsoletePaper.add(body);
        }
      } else {
        final rec = ui.PictureRecorder();
        final canvas = Canvas(rec);
        canvas.drawPicture(previous);
        canvas.scale(w / size.width, h / size.height);
        // Fallback when no separate body picture was retained.
        canvas.drawRect(
          Rect.fromLTWH(0, size.height - 32, size.width, 24),
          Paint()..color = l.paper,
        );
        _paintPaperLabel(
          canvas,
          size,
          next,
          l.folioInk,
          size.height - 30,
          size.width,
        );
        updated = rec.endRecording();
      }
      displayLists[i] = updated;
      _pictureFolios[updated] = next;
      obsoletePaper.add(previous);
      final oldTexture = cache.remove(i);
      if (oldTexture != null) obsoleteTextures.add(oldTexture);
    }
    if (obsoletePaper.isEmpty) return false;
    _setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final p in obsoletePaper) {
        p.dispose();
      }
      for (final image in obsoleteTextures) {
        image.dispose();
      }
    });
    return true;
  }

  // A texture is usable only if its page-local bookmark state still agrees
  // with storage and with the layout geometry that positions the ribbon.
  _BookmarkTextureState _bookmarkTextureState(Layout l, int i) {
    final marked = _onPageBookmarks(i, l).isNotEmpty;
    return marked ? (true, _bookmarkTop, l.margin) : (false, 0.0, 0.0);
  }

  bool _hasCurrentTexture(Layout l, int i) {
    final image = cache[i];
    return image != null &&
        _textureBookmarks[image] == _bookmarkTextureState(l, i);
  }

  void _dropStaleBookmarkTextures(Layout l) {
    if (cache.isEmpty) return;
    for (final i in cache.keys.toList()) {
      if (!l.isSealed(i) || !_hasCurrentTexture(l, i)) {
        final image = cache.remove(i);
        if (image != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) => image.dispose());
        }
      }
    }
  }

  Future<void> _texture(
    Layout l,
    int i,
    int token, {
    Set<int>? pinned,
    bool required = false,
    int priority = 1,
  }) {
    final picture = displayLists[i];
    if (picture == null || token != epoch) return Future<void>.value();
    _dropStaleBookmarkTextures(l);
    if (_hasCurrentTexture(l, i)) return Future<void>.value();
    final bookmarkState = _bookmarkTextureState(l, i);
    final sourceW = (l.size.width * dpr).round();
    final bodyH = (l.size.height * dpr).round();
    if (sourceW <= 0 || bodyH <= 0) return Future<void>.value();
    final paperInsets = _turnPaperInsets;
    final scaleY = bodyH / l.size.height;
    final top = _readerPaperEdgePixels(paperInsets.top, scaleY);
    final bottom = _readerPaperEdgePixels(paperInsets.bottom, scaleY);
    final sourceH = bodyH + top + bottom;
    final pageBytes = 4 * sourceW * sourceH;
    // Keep the original pixel density. A higher-density viewport may keep
    // just the active pair, rather than reducing quality or retaining three.
    const softBudget = 32 * 1024 * 1024;
    const pairCeiling = 96 * 1024 * 1024;
    if (pageBytes * 2 > pairCeiling || max(sourceW, sourceH) > 8192) {
      return Future<void>.value();
    }
    final maxTextures = max(2, min(3, softBudget ~/ pageBytes));
    final key = (token, i, bookmarkState);
    bool valid({required bool isRequired}) =>
        mounted &&
        !exiting &&
        foreground &&
        token == epoch &&
        layout == l &&
        _turnPaperInsets == paperInsets &&
        displayLists[i] == picture &&
        _bookmarkTextureState(l, i) == bookmarkState &&
        (isRequired || (phase == Motion.idle && !loading && !menu));
    final existing = _textures[key];
    if (existing != null) {
      if (required && !existing.required) {
        existing.required = true;
        existing.priority = 0;
        existing.pinned = pinned ?? existing.pinned;
        existing.isValid = () => valid(isRequired: true);
      } else if (priority < existing.priority) {
        existing.priority = priority;
      }
      return existing.done.future;
    }
    final job = _RasterJob(
      key: key,
      pageIndex: i,
      required: required,
      priority: required ? 0 : priority,
      pinned: pinned,
      isValid: () => valid(isRequired: required),
      run: (active) async {
        ui.Picture? sheet;
        try {
          if (!active.isValid()) return;
          _dropStaleBookmarkTextures(l);
          if (_hasCurrentTexture(l, i)) return;
          final activePinned = active.pinned;
          if (cache.length >= maxTextures && activePinned != null) {
            for (final old in cache.keys.toList()) {
              if (activePinned.contains(old)) continue;
              final evicted = cache.remove(old)!;
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => evicted.dispose(),
              );
              break;
            }
          }
          if (cache.length >= maxTextures) return;
          if (top != 0 || bottom != 0 || bookmarkState.$1) {
            // Capture paper under BOTH system bars in the exact same
            // texture as the original body. The body picture and layout
            // are unchanged; only the raster used by Turn grows.
            final recorder = ui.PictureRecorder();
            final canvas = Canvas(recorder);
            canvas.drawColor(l.paper, BlendMode.src);
            canvas.save();
            canvas.clipRect(
              Rect.fromLTWH(
                0,
                top.toDouble(),
                sourceW.toDouble(),
                bodyH.toDouble(),
              ),
            );
            canvas.translate(0, top.toDouble());
            canvas.drawPicture(picture);
            if (bookmarkState.$1) {
              canvas.save();
              canvas.clipRect(Rect.fromLTWH(0, 0, l.size.width, l.size.height));
              canvas.scale(sourceW / l.size.width, scaleY);
              _paintPageBookmark(
                canvas,
                l.size,
                bookmarkState.$2,
                l.paper,
                margin: bookmarkState.$3,
              );
              canvas.restore();
            }
            canvas.restore();
            sheet = recorder.endRecording();
          }
          final source = sheet ?? picture;
          final result =
              await (widget.rasterizeTurnPage?.call(source, sourceW, sourceH) ??
                  source.toImage(sourceW, sourceH));
          if (!active.isValid() ||
              _hasCurrentTexture(l, i) ||
              cache.length >= maxTextures) {
            result.dispose();
          } else {
            final stale = cache.remove(i);
            if (stale != null) {
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => stale.dispose(),
              );
            }
            _textureBookmarks[result] = bookmarkState;
            cache[i] = result;
          }
        } finally {
          sheet?.dispose();
        }
      },
    );
    _textures[key] = job;
    _rasterQueue.add(job);
    unawaited(_drainRasterQueue());
    return job.done.future;
  }

  Future<void> _drainRasterQueue() async {
    if (_rasterRunning) return;
    _rasterRunning = true;
    try {
      while (_rasterQueue.isNotEmpty) {
        // Drop stale speculative jobs immediately before selecting the next GPU raster.
        for (var idx = _rasterQueue.length - 1; idx >= 0; idx--) {
          final item = _rasterQueue[idx];
          if (!item.isValid()) {
            _rasterQueue.removeAt(idx);
            _textures.remove(item.key);
            if (!item.done.isCompleted) item.done.complete();
          }
        }
        if (_rasterQueue.isEmpty) break;
        // L0/L1 required turn jobs always preempt L2 forward and L3 reverse prefetch.
        var best = 0;
        for (var idx = 1; idx < _rasterQueue.length; idx++) {
          final a = _rasterQueue[idx], b = _rasterQueue[best];
          final aScore = a.required
              ? 0
              : (a.pageIndex == page + dir ? 1 : a.priority + 1);
          final bScore = b.required
              ? 0
              : (b.pageIndex == page + dir ? 1 : b.priority + 1);
          if (aScore < bScore) best = idx;
        }
        final job = _rasterQueue.removeAt(best);
        try {
          await job.run(job);
        } catch (_) {
        } finally {
          _textures.remove(job.key);
          if (!job.done.isCompleted) job.done.complete();
        }
      }
    } finally {
      _rasterRunning = false;
    }
  }

  void _pruneFrames(Layout l, {int? low, int? high}) {
    for (final k in displayLists.keys.toList()) {
      if (k >= (low ?? page - 1) && k <= (high ?? page + 1)) continue;
      final image = cache.remove(k),
          picture = displayLists.remove(k),
          body = _bodyPictures.remove(k);
      l.free(k);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        image?.dispose();
        picture?.dispose();
        body?.dispose();
      });
    }
  }

  void _scheduleFrames(Layout l, int target, int token) {
    if (token == epoch) _refreshPaperFolios(l);
    if (_canPaintPaper && l.paper != _effectivePaper) {
      _queuePaperRefresh();
      return;
    }
    _prefetchTimer?.cancel();
    if (_scrollMode) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !exiting && token == epoch) _requestScrollWindow();
      });
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || exiting || token != epoch) return;
      _prefetchTimer?.cancel();
      _prefetchTimer = Timer(const Duration(milliseconds: 28), () {
        unawaited(_prefetchFrames(l, target, token));
      });
    });
  }

  Future<void> _prefetchFrames(Layout l, int target, int token) async {
    bool current() =>
        mounted &&
        foreground &&
        idle &&
        a == null &&
        token == epoch &&
        layout == l;
    if (!current()) return;
    final needsTextures = _wantsCurl;
    if (needsTextures) {
      try {
        await _texture(l, target, token, priority: 0);
      } catch (_) {}
    }
    final neighbors = <(int, int)>[(target + dir, 1), (target - dir, 2)];
    for (final (i, prio) in neighbors) {
      if (!current()) return;
      if (i < 0) continue;
      try {
        await l.ensurePage(i, current);
        if (!current()) return;
        await render(l, i, token);
        if (!current()) return;
        if (needsTextures) await _texture(l, i, token, priority: prio);
      } catch (_) {}
    }
  }
}

class _RasterJob {
  _RasterJob({
    required this.key,
    required this.pageIndex,
    required this.required,
    required this.priority,
    required this.pinned,
    required this.isValid,
    required this.run,
  });

  final (int, int, _BookmarkTextureState) key;
  final int pageIndex;
  bool required;
  int priority;
  Set<int>? pinned;
  bool Function() isValid;
  final Future<void> Function(_RasterJob job) run;
  final Completer<void> done = Completer<void>();
}
