part of '../main.dart';

extension _ReaderScroll on _Reader {
  bool get _scrollMode => settings['mode'] == 2;

  void _bindScroll(Layout l, int index, int anchor) {
    final old = _continuous;
    old?.removeListener(_scrollMoved);
    if (!_scrollMode) {
      _continuous = null;
    } else {
      final extent = l.stripHeight(index);
      final rects =
          b.pdf > 0 || anchor <= l.starts[index] || anchor >= l.end(index)
          ? <Rect>[]
          : l.rects(index, anchor, min(anchor + 1, l.end(index)));
      final y = rects.isEmpty
          ? 0.0
          : (rects.first.top - l.stripInset)
                .clamp(0.0, max(0.0, extent - 1))
                .toDouble();
      _continuous = ScrollController(
        initialScrollOffset: l.stripStart(index) + y,
        keepScrollOffset: false,
      )..addListener(_scrollMoved);
    }
    final controller = _continuous;
    if (controller != null) {
      // Scrollable keeps its existing ScrollPosition when only the controller
      // changes, so a jump within continuous mode must apply the new anchor
      // after the new controller attaches.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            exiting ||
            !_scrollMode ||
            !identical(_continuous, controller) ||
            !controller.hasClients) {
          return;
        }
        final position = controller.position;
        final target = controller.initialScrollOffset
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble();
        if ((position.pixels - target).abs() > .5) controller.jumpTo(target);
      });
    }
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
  }

  (int, Offset) _scrollHit(Layout l, Offset point) {
    final controller = _continuous;
    if (!_scrollMode || controller == null || !controller.hasClients) {
      return (page, point);
    }
    final absolute = max(0.0, controller.offset + point.dy);
    final index = l.stripAt(absolute);
    return (
      index,
      Offset(point.dx, l.stripInset + absolute - l.stripStart(index)),
    );
  }

  double _scrollScreenTop(Layout l, int index) {
    final controller = _continuous;
    if (!_scrollMode || controller == null || !controller.hasClients) return 0;
    return l.stripStart(index) - l.stripInset - controller.offset;
  }

  void _scrollMoved({bool selectionEnded = false}) {
    if (!mounted || exiting || loading || menu || !_scrollMode) return;
    if (a != null && !selectionEnded) {
      if (rangeDrag != null) _requestScrollWindow();
      return;
    }
    final l = layout, controller = _continuous;
    if (l == null || controller == null || !controller.hasClients) return;
    final (target, location) = _scrollHit(l, Offset(l.margin + 1, 0));
    if (l.isSealed(target) && displayLists.containsKey(target)) {
      final previous = _visibleOffset;
      final hit = b.pdf == 0 ? l.dragGlyph(target, location) : null;
      final start = l.starts[target];
      final anchor = hit != null && hit.$1 >= start && hit.$1 < l.end(target)
          ? hit.$1
          : start;
      final changedPage = page != target;
      if (changedPage) tick(end: true);
      page = target;
      if (previous != anchor) {
        if (_annotationPeek != null) {
          _annotationPeek = anchor;
        } else {
          m['pos'] = anchor;
          if (widget.previewOnly) {
            widget.onPreviewAnchor?.call(anchor);
          } else {
            rememberQuote();
            queueProgress();
          }
        }
      }
      if (changedPage) {
        begin();
        _setState(() {});
      }
    }
    _requestScrollWindow();
  }

  void _requestScrollWindow() {
    if (_scrollFillRunning) {
      _scrollFillAgain = true;
      return;
    }
    unawaited(_fillScrollWindow());
  }

  Future<void> _fillScrollWindow() async {
    final l = layout;
    final token = epoch;
    bool valid() =>
        mounted &&
        !exiting &&
        !loading &&
        !menu &&
        foreground &&
        _scrollMode &&
        (a == null || rangeDrag != null) &&
        epoch == token &&
        layout == l;
    if (l == null || !valid()) return;
    _scrollFillRunning = true;
    try {
      do {
        _scrollFillAgain = false;
        final c = _continuous;
        final pixels = c?.hasClients == true
            ? c!.offset
            : (c?.initialScrollOffset ?? 0.0);
        final focus = l.stripAt(pixels), wanted = pixels + l.size.height * 1.55;
        while (!l.complete && l.stripTotal < wanted) {
          final before = l.sealedStrips;
          await l.ensurePage(before + 3, valid);
          if (!valid()) return;
          if (before == l.sealedStrips && !l.complete) break;
          _setState(() {});
        }
        final ahead = l.stripAt(wanted);
        final behind = l.stripAt(max(0.0, pixels - l.size.height * .40));
        for (final i in [
          focus,
          for (var n = focus + 1; n <= ahead; n++) n,
          for (var n = focus - 1; n >= behind; n--) n,
        ]) {
          if (!valid()) return;
          if (_scrollFillAgain && c?.hasClients == true) {
            final nowPx = c!.offset;
            final nowBehind = l.stripAt(max(0.0, nowPx - l.size.height * .40));
            final nowAhead = l.stripAt(nowPx + l.size.height * 1.55);
            if (i < nowBehind || i > nowAhead) break;
          }
          if (!l.isSealed(i) || displayLists.containsKey(i)) continue;
          try {
            await render(l, i, token);
            if (valid() && displayLists.containsKey(i)) _setState(() {});
          } catch (_) {
            // Keep adjacent pages reachable if this one fails to render.
          }
        }
        if (!valid()) return;
        _pruneFrames(l, low: behind, high: ahead + 1);
        if (a == null && page != focus && displayLists.containsKey(focus))
          _scrollMoved();
        if (l.complete) warm(l);
      } while (_scrollFillAgain && valid());
    } finally {
      _scrollFillRunning = false;
      // A resize or a jump can invalidate a running window after the new
      // viewport requested its first range.
      if (_scrollFillAgain && mounted && !exiting && _scrollMode) {
        _scrollFillAgain = false;
        _requestScrollWindow();
      }
    }
  }

  Widget _scrollViewport(Layout l, Size s) {
    final controller = _continuous!;
    Widget strip(int index) {
      final picture = _paperPaintBusy
          ? (index == page ? heldDisplayList : _paperGhosts[index])
          : displayLists[index];
      return picture == null
          ? ColoredBox(
              color: _paperTransitionFrom ?? l.paper,
              child: const Center(child: CupertinoActivityIndicator()),
            )
          : RepaintBoundary(
              child: CustomPaint(
                painter: _ScrollSlicePainter(
                  picture,
                  l.stripInset,
                  (l.size.width * dpr).round() / s.width,
                  (l.size.height * dpr).round() / s.height,
                ),
              ),
            );
    }

    int? cachedFirst, cachedLast, cachedStrips;
    Widget? cachedChild;
    return SingleChildScrollView(
      key: const ValueKey('continuous-reader'),
      controller: controller,
      physics: a != null || loading || exiting || _paperPaintBusy
          ? const NeverScrollableScrollPhysics()
          : const ClampingScrollPhysics(),
      child: AnimatedBuilder(
        animation: controller,
        builder: (_, __) {
          final px = controller.hasClients
              ? controller.offset
              : controller.initialScrollOffset;
          final first = l.stripAt(max(0.0, px - s.height * .35));
          final last = l.stripAt(px + s.height * 1.35);
          final strips = l.sealedStrips;
          if (cachedChild != null &&
              cachedFirst == first &&
              cachedLast == last &&
              cachedStrips == strips) {
            return cachedChild!;
          }
          cachedFirst = first;
          cachedLast = last;
          cachedStrips = strips;
          return cachedChild = SizedBox(
            width: s.width,
            height: l.stripTotal,
            child: Stack(
              children: [
                for (var i = first; i <= last && i < l.sealedStrips; i++)
                  Positioned(
                    key: ValueKey('scroll-strip-$i'),
                    top: l.stripStart(i),
                    height: l.stripHeight(i),
                    left: 0,
                    right: 0,
                    child: strip(i),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
