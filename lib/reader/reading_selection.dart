part of '../main.dart';

extension _ReaderSelection on _Reader {
  bool get _pagedSelection => (settings['mode'] ?? 0) == 0 && b.pdf == 0;

  void _cancelSelectionCurlTimer() {
    _selectionCurlTimer?.cancel();
    _selectionCurlTimer = null;
    _selectionCurlDirection = 0;
  }

  int _selectionCurlEdge(Offset? point) {
    if (point == null ||
        measured == null ||
        point.dy < 0 ||
        point.dy > measured!.height)
      return 0;
    final width = measured!.width, edge = min(38.0, width * .105);
    if (point.dx <= edge) return -1;
    if (point.dx >= width - edge) return 1;
    return 0;
  }

  void _trackSelectionCurl(Offset finger, RangeDrag movement) {
    _selectionCurlFinger = finger;
    final side = _selectionCurlEdge(_selectionViewportPoint(finger));
    if (_selectionCurlOwner != null) {
      // Moving back off the edge before the target is ready cancels the
      // speculative turn. Once its animation starts, land on one page.
      if (phase == Motion.preparing && side != dir) {
        _selectionCurlOwner = null;
        reset();
      }
      return;
    }
    if (side == 0 ||
        (_selectionCurlDirection != 0 && side != _selectionCurlDirection)) {
      _cancelSelectionCurlTimer();
    }
    if (side == 0 || _selectionCurlTimer != null || !idle || !foreground)
      return;
    final l = layout!;
    if (page + side < 0 && !l.windowed ||
        page + side >= l.pages.length && l.complete)
      return;
    _selectionCurlDirection = side;
    final token = epoch, origin = page;
    _selectionCurlTimer = Timer(const Duration(milliseconds: 280), () {
      _cancelSelectionCurlTimer();
      final pointer = _selectionCurlFinger;
      if (!mounted ||
          !idle ||
          !foreground ||
          token != epoch ||
          page != origin ||
          !identical(rangeDrag, movement) ||
          pointer == null ||
          _selectionCurlEdge(_selectionViewportPoint(pointer)) != side)
        return;
      unawaited(_turnSelection(page + side, side, movement, pointer));
    });
  }

  Future<void> _turnSelection(
    int target,
    int direction,
    RangeDrag movement,
    Offset pointer,
  ) async {
    _selectionCurlOwner = movement;
    if (target < 0 && layout!.windowed) {
      // The previous chapter is outside the cold layout window. Use the
      // maintainable chapter seek path, but never discard the global range.
      await reload(pos: layout!.baseOffset - 1, retainSelection: true);
      if (mounted && !exiting && !loading && a != null) {
        _selectionCrossedLeaf = true;
        _selectionPage = page;
        _extendSelection(
          pointer,
          movementOverride: movement,
          arrival: direction,
        );
      }
    } else {
      dir = direction;
      await _prepareTurn(fromDrag: false, selecting: movement);
    }
    if (!mounted || !identical(_selectionCurlOwner, movement)) return;
    _selectionCurlOwner = null;
    final finger = _selectionCurlFinger;
    if (identical(rangeDrag, movement) &&
        finger != null &&
        page != target - direction) {
      _trackSelectionCurl(finger, movement);
    }
  }

  bool get _crossPageSelection =>
      _scrollMode && b.pdf == 0 && _continuous?.hasClients == true;

  Offset? _selectionViewportPoint(Offset global) {
    final box = key.currentContext?.findRenderObject();
    return box is RenderBox ? box.globalToLocal(global) : null;
  }

  void _stopSelectionScroll() {
    _selectionEdgeTimer?.cancel();
    _selectionEdgeTimer = null;
    _selectionPointer = null;
  }

  double _selectionEdgeDelta(Offset finger, double height) {
    const edge = 42.0;
    final strength = finger.dy < edge
        ? -(edge - finger.dy)
        : finger.dy > height - edge
        ? finger.dy - (height - edge)
        : 0.0;
    return (strength / edge).clamp(-1.0, 1.0) * 12;
  }

  void _trackSelectionEdge(Offset global) {
    final local = _selectionViewportPoint(global);
    final height = measured?.height ?? 0;
    if (local == null ||
        height <= 84 ||
        _selectionEdgeDelta(local, height) == 0) {
      _stopSelectionScroll();
      return;
    }
    _selectionPointer = global;
    _selectionEdgeTimer ??= Timer.periodic(const Duration(milliseconds: 16), (
      _,
    ) {
      final finger = _selectionPointer, controller = _continuous;
      final point = finger == null ? null : _selectionViewportPoint(finger);
      if (!mounted ||
          exiting ||
          !foreground ||
          menu ||
          rangeDrag == null ||
          !_crossPageSelection ||
          controller == null ||
          point == null) {
        _stopSelectionScroll();
        return;
      }
      final step = _selectionEdgeDelta(point, measured!.height);
      final position = controller.position;
      final next = (position.pixels + step)
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble();
      if ((next - position.pixels).abs() < .25) {
        if (step <= 0 || layout?.complete == true) {
          _stopSelectionScroll();
        } else {
          _requestScrollWindow();
        }
        return;
      }
      controller.jumpTo(next);
      _extendSelection(finger!);
      if (mounted) _setState(() {});
    });
  }

  void select(Offset o, Offset finger) {
    if (widget.previewOnly || !idle) return;
    final l = layout!;
    final (target, mapped) = _scrollHit(l, o);
    if (!l.isSealed(target) || !displayLists.containsKey(target)) return;
    if (b.pdf > 0) {
      _startPdfSelection(l, target, mapped);
      return;
    }
    final range = l.hit(target, mapped, word: true);
    if (range == null || range.$1 >= range.$2) return;
    _setState(() {
      clear();
      _selectionPage = target;
      _selectionGrab = Offset.zero;
      a = range.$1;
      z = range.$2;
      rangeDrag = RangeDrag(range.$1, range.$2, finger, mapped);
      tools = false;
    });
    leafHaptics.play(LeafHapticIntent.textSelection);
  }

  void moveSelection(Offset finger) {
    if (b.pdf > 0) {
      _movePdfSelection(finger);
      return;
    }
    final movement = rangeDrag;
    if (movement == null || layout == null) return;
    if (!movement.moved && (finger - movement.finger).distance < 4) return;
    if (_crossPageSelection) {
      _trackSelectionEdge(finger);
    } else if (_pagedSelection) {
      _trackSelectionCurl(finger, movement);
      if (_selectionCurlOwner != null || loading) return;
    }
    _extendSelection(finger);
  }

  void _extendSelection(
    Offset finger, {
    RangeDrag? movementOverride,
    int arrival = 0,
  }) {
    final movement = movementOverride ?? rangeDrag, l = layout;
    if (movement == null || l == null) return;
    (int, int)? glyph;
    if (_crossPageSelection) {
      final local = _selectionViewportPoint(finger);
      if (local == null) return;
      final pointer = local + _selectionGrab;
      final (index, caret) = _scrollHit(
        l,
        Offset(pointer.dx, pointer.dy.clamp(0.0, l.size.height - 1).toDouble()),
      );
      if (!l.isSealed(index) || !displayLists.containsKey(index)) {
        _requestScrollWindow();
        return;
      }
      glyph = l.dragGlyph(index, caret);
    } else if (_pagedSelection && _selectionCrossedLeaf) {
      final point = _selectionViewportPoint(finger);
      if (point == null) return;
      final caret = point + _selectionGrab;
      final nearEdge = arrival > 0 ? l.margin : l.size.width - l.margin;
      glyph = l.dragGlyph(
        page,
        Offset(arrival == 0 ? caret.dx : nearEdge, caret.dy),
      );
    } else {
      glyph = l.dragGlyph(
        _selectionPage ?? page,
        movement.caret + finger - movement.finger,
      );
    }
    if (glyph == null) return;
    final (low, high) = movement.span(glyph);
    if (high <= low) return;
    if (movement.moved && a == low && z == high) return;
    _setState(() {
      movement.moved = true;
      a = low;
      z = high;
    });
  }

  void endSelectionDrag() {
    if (b.pdf > 0) {
      _endPdfSelection();
      return;
    }
    _stopSelectionScroll();
    _cancelSelectionCurlTimer();
    _selectionCurlFinger = null;
    if (_selectionCurlOwner != null && phase == Motion.preparing) {
      _selectionCurlOwner = null;
      reset();
    }
    if (rangeDrag == null) return;
    _setState(() {
      handlePointer = null;
      rangeDrag = null;
    });
    if (_crossPageSelection) _scrollMoved(selectionEnded: true);
  }

  List<Widget> selection(Layout l) {
    Widget slot(Widget? content) => Positioned.fill(
      key: const ValueKey('selection-transition'),
      child: _MenuMotion(content),
    );
    if (a == null ||
        z == null ||
        (_selectionCurlOwner != null && phase == Motion.settling)) {
      return [slot(null)];
    }
    final selectionIndex = _selectionPage ?? page;
    final screenTop = _scrollScreenTop(l, selectionIndex);
    final crossPage = _crossPageSelection;
    final boxes = <Rect>[];
    Rect? leadingRect, trailingRect;
    if (crossPage) {
      final (first, _) = _scrollHit(l, Offset.zero);
      final (last, _) = _scrollHit(l, Offset(0, l.size.height));
      final viewport = Offset.zero & l.size;
      for (var index = first; index <= last; index++) {
        if (!l.isSealed(index) || !displayLists.containsKey(index)) continue;
        if (a! >= l.end(index) || z! <= l.starts[index]) continue;
        final top = _scrollScreenTop(l, index);
        final rects = l
            .rects(index, a!, z!, fullLine: true)
            .map((box) => box.translate(0, top))
            .toList(growable: false);
        if (rects.isEmpty) continue;
        if (a! >= l.starts[index] && viewport.contains(rects.first.center)) {
          leadingRect = rects.first;
        }
        if (z! <= l.end(index) && viewport.contains(rects.last.center)) {
          trailingRect = rects.last;
        }
        for (final rect in rects) {
          final clipped = rect.intersect(viewport);
          if (!clipped.isEmpty) boxes.add(clipped);
        }
      }
    } else {
      boxes.addAll(
        l
            .rects(selectionIndex, a!, z!, fullLine: true)
            .map((box) => box.translate(0, screenTop)),
      );
      if (boxes.isNotEmpty) {
        if (!_pagedSelection || a! >= l.starts[selectionIndex]) {
          leadingRect = boxes.first;
        }
        if (!_pagedSelection || z! <= l.end(selectionIndex)) {
          trailingRect = boxes.last;
        }
      }
    }
    if (boxes.isEmpty) return [slot(null)];
    final dark = l.paper.computeLuminance() < .25;
    final handleInk = dark
        ? LeafReaderSemanticTokens.selectionFor(LeafPrimitiveColors.paperNight)
        : _selectionBlue;
    final fg = _ReaderFloatingStyle(dark).foreground;
    final palette = annotationMenu == _AnnotationMenu.palette;

    Widget handle(bool leading, Rect r) {
      final x = leading ? r.left : r.right;
      const h = 44.0;
      // Hit regions remain offset vertically even when both handles are on
      // one glyph. Paint may extend past those regions to meet the line edge.
      final top = leading ? r.center.dy - h : r.center.dy;
      final left = (x - 22).clamp(0.0, max(0.0, l.size.width - 44)).toDouble();
      return Positioned(
        key: ValueKey(leading ? 'selection-start' : 'selection-end'),
        left: left,
        top: top,
        width: 44,
        height: h,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) {
            if (handlePointer != null) return;
            leafHaptics.play(LeafHapticIntent.textSelection);
            handlePointer = event.pointer;
            final pointer = _selectionViewportPoint(event.position);
            if ((crossPage || _pagedSelection) && pointer != null) {
              _selectionGrab = Offset(x, r.center.dy) - pointer;
            }
            rangeDrag = RangeDrag(
              leading ? z! : a!,
              leading ? a! : z!,
              event.position,
              Offset(x, r.center.dy - screenTop),
            );
          },
          onPointerMove: (event) {
            if (event.pointer == handlePointer) moveSelection(event.position);
          },
          onPointerUp: (event) {
            if (event.pointer == handlePointer) endSelectionDrag();
          },
          onPointerCancel: (event) {
            if (event.pointer == handlePointer) endSelectionDrag();
          },
          child: Semantics(
            label: leading ? '选区起点' : '选区终点',
            child: CustomPaint(
              painter: _RangeHandle(x - left, leading, r.height, handleInk),
            ),
          ),
        ),
      );
    }

    final w = min(310.0, max(1.0, l.size.width - 2 * LeafSpacing.xs));
    final box = boxes.reduce((first, next) => first.expandToInclude(next));

    Widget option(String title, VoidCallback use, {bool red = false}) =>
        CupertinoButton(
          padding: const EdgeInsets.symmetric(
            horizontal: LeafSpacing.xs,
            vertical: LeafSpacing.xxs,
          ),
          minimumSize: const Size.square(LeafSpacing.target),
          pressedOpacity: LeafMotion.pressOpacity,
          onPressed: use,
          child: _ReaderGlassInkShield(
            paper: l.paper,
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: LeafTypography.action.copyWith(
                color: red ? _ReaderFloatingStyle(dark).destructive : fg,
              ),
            ),
          ),
        );
    Widget paletteButton(int n) => SizedBox(
      width: LeafSpacing.target,
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size(0, 44),
        onPressed: () => mark(n),
        child: Semantics(
          label: n == 5 ? '下划线' : '${inkLabels[n]}高亮',
          selected: selected?['color'] == n,
          child: _ReaderGlassInkShield(
            paper: l.paper,
            dot: true,
            child: n == 5
                ? LeafIcon(
                    LeafSymbol.underline,
                    size: LeafIconMetrics.inline,
                    color: fg,
                  )
                : Container(
                    width: min(16.0, w / 10),
                    height: min(16.0, w / 10),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _paletteDots[n],
                      border: selected?['color'] == n
                          ? Border.all(color: fg, width: 1)
                          : null,
                    ),
                  ),
          ),
        ),
      ),
    );
    void search() {
      final query = b.text
          .substring(a!, z)
          .trim()
          .characters
          .take(110)
          .toString();
      _setState(clear);
      panel(2, initialSearch: query);
    }

    final existingNote = (selected?['note'] as String? ?? '').trim().isNotEmpty;
    final actions = palette
        ? <Widget>[for (int n = 0; n <= 5; n++) paletteButton(n)]
        : <Widget>[
            option(
              '高亮',
              () {
                leafSound.play(
                  Cue.select,
                  const SoundPlayOptions(emphasis: Emphasis.subtle),
                );
                leafHaptics.play(LeafHapticIntent.optionToggle);
                _setState(() => annotationMenu = _AnnotationMenu.palette);
              },
            ),
            option(existingNote ? '编辑笔记' : '笔记', () => mark(-1)),
            option('复制', () => mark(-2)),
            option('查找', search),
            if (selected != null) option('删除标记', () => mark(-3), red: true),
          ];
    return [
      if (selected == null ||
          (_pagedSelection &&
              _selectionCrossedLeaf &&
              (a != selected?['a'] || z != selected?['b'])))
        for (final r in boxes)
          Positioned.fromRect(
            rect: palette ? r.deflate(.1) : r,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: dark
                      ? LeafReaderSemanticTokens.selectionWashFor(
                          LeafPrimitiveColors.paperNight,
                        )
                      : _selectionWash,
                  borderRadius: palette
                      ? BorderRadius.circular(4.2)
                      : BorderRadius.zero,
                ),
              ),
            ),
          ),
      slot(
        menu || rangeDrag?.moved == true
            ? null
            : CustomSingleChildLayout(
                delegate: _SelectionMenuLayout(box, w),
                child: Semantics(
                  container: true,
                  label: palette ? '高亮调色盘' : '选区操作',
                  child: ReaderGlassSurface(
                    radius: LeafRadius.selection,
                    paper: l.paper,
                    key: const ValueKey('reader-selection-menu'),
                    dark: dark,
                    child: SingleChildScrollView(
                      primary: false,
                      padding: const EdgeInsets.symmetric(
                        horizontal: LeafSpacing.xxs,
                      ),
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: LeafSpacing.xxs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: actions,
                      ),
                    ),
                  ),
                ),
              ),
      ),
      if (!menu && !palette) ...[
        if (leadingRect != null) handle(true, leadingRect),
        if (trailingRect != null) handle(false, trailingRect),
      ],
    ];
  }
}
