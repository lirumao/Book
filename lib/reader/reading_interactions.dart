part of '../main.dart';

extension _ReaderInteractions on _Reader {
  void tap(Offset o) async {
    if (!idle) return;
    if (widget.previewOnly) {
      final width = layout?.size.width;
      if (!_scrollMode && width != null && o.dx < width * .27) {
        await turn(-1);
      } else if (!_scrollMode && width != null && o.dx > width * .73) {
        await turn(1);
      } else {
        leafSound.play(Cue.tap, const SoundPlayOptions(emphasis: Emphasis.subtle));
        leafHaptics.play(LeafHapticIntent.buttonTap);
        _setState(() => tools = !tools);
        widget.onChromeChange?.call();
      }
      return;
    }
    tick(interaction: true);
    if (a != null || _pdfSelection != null || _pdfStart != null) {
      _setState(clear);
      return;
    }
    final l = layout!;
    final (targetPage, mapped) = _scrollHit(l, o);
    if (!l.isSealed(targetPage) || !displayLists.containsKey(targetPage)) {
      if (_scrollMode) {
        leafSound.play(
          Cue.tap,
          const SoundPlayOptions(emphasis: Emphasis.subtle),
        );
        leafHaptics.play(LeafHapticIntent.buttonTap);
        _setState(() => tools = !tools);
      }
      return;
    }
    o = mapped;
    if (b.pdf > 0 && o.dy >= 36 && o.dy <= l.size.height - 38) {
      final token = epoch;
      try {
        final target = await bridge.invokeMethod<int>('pdfGotoAt', {
          'id': widget.id,
          'page': targetPage,
          'x': o.dx / l.size.width,
          'y': (o.dy - 36) / max(1.0, l.size.height - 74),
          'aspect': l.size.width / max(1.0, l.size.height - 74),
        });
        if (!mounted || !idle || token != epoch) return;
        if (target != null &&
            target >= 0 &&
            target < b.pdf &&
            target != targetPage) {
          sourceStack.add(_visibleOffset);
          await reload(pos: target);
          return;
        }
      } on MissingPluginException {
        // Browsing raster pages remains available.
      } on PlatformException {
        if (!mounted || token != epoch || !idle) return;
      }
    }
    for (final p in l.pages[targetPage]) {
      if (!l.area(p).contains(o)) continue;
      BookLink? bestLink;
      Rect? bestRect;
      double bestDistance = double.infinity;
      for (final link in p.block.links) {
        final start = link.start, end = link.end;
        if (link.target == null ||
            start < 0 ||
            end > p.block.text.length ||
            start >= end ||
            p.block.start + end <= p.a ||
            p.block.start + start >= p.b) {
          continue;
        }
        for (final rect in l.rects(
          targetPage,
          p.block.start + start,
          p.block.start + end,
        )) {
          // Compact marker artwork should not make the note harder to tap.
          final target = link.target!;
          final isNote =
              target.isFootnote || (target.note?.isNotEmpty ?? false);
          final hitArea = isNote
              ? Rect.fromCenter(
                  center: rect.center,
                  width: max(24.0, rect.width + 8),
                  height: max(24.0, rect.height + 8),
                )
              : rect.inflate(4);
          if (!hitArea.contains(o)) continue;
          final distance = rect.contains(o)
              ? 0.0
              : (rect.center - o).distanceSquared;
          if (distance < bestDistance) {
            bestDistance = distance;
            bestRect = rect;
            bestLink = link;
          }
        }
        if (bestDistance == 0) break;
      }
      if (bestLink != null && bestRect != null) {
        final label = p.block.text.substring(bestLink.start, bestLink.end);
        final view = key.currentContext?.findRenderObject();
        final anchor = view is RenderBox
            ? view.localToGlobal(
                bestRect.center.translate(0, _scrollScreenTop(l, targetPage)),
              )
            : null;
        await openTarget(bestLink.target!, anchor: anchor, label: label);
        return;
      }
      if (l.hasImage(p.block)) {
        try {
          final bytes = await imageBytes(p.block);
          if (!mounted) return;
          if (bytes != null)
            await zoom(bytes);
          else
            await message(context, '这张插图未包含有效的图像资源。');
        } catch (_) {
          if (mounted) await message(context, '这张插图无法读取。');
        }
        return;
      }
    }
    var hit = l.hit(targetPage, o);
    if (hit != null) {
      for (var r in marks.reversed) {
        if (verifiedAnnotationOffset(b.text, r) == null) continue;
        if (hit.$1 >= r['a'] &&
            hit.$1 < r['b'] &&
            l
                .rects(targetPage, r['a'], r['b'])
                .any((box) => box.inflate(2).contains(o))) {
          leafSound.play(
            Cue.select,
            const SoundPlayOptions(emphasis: Emphasis.subtle),
          );
          leafHaptics.play(LeafHapticIntent.textSelection);
          _setState(() {
            annotationMenu = _AnnotationMenu.actions;
            _selectionPage = targetPage;
            selected = r;
            a = r['a'];
            z = r['b'];
            tools = false;
          });
          return;
        }
      }
    }
    if (_scrollMode) {
      leafSound.play(Cue.tap, const SoundPlayOptions(emphasis: Emphasis.subtle));
      leafHaptics.play(LeafHapticIntent.buttonTap);
      _setState(() => tools = !tools);
    } else if (o.dx < l.size.width * .27) {
      turn(-1);
    } else if (o.dx > l.size.width * .73) {
      turn(1);
    } else {
      leafSound.play(Cue.tap, const SoundPlayOptions(emphasis: Emphasis.subtle));
      leafHaptics.play(LeafHapticIntent.buttonTap);
      _setState(() => tools = !tools);
    }
  }

  Future<void> openTarget(
    BookTarget target, {
    Offset? anchor,
    String? label,
  }) async {
    final body = target.note?.trim() ?? '';
    if (target.isFootnote || body.isNotEmpty) {
      leafSound.play(Cue.open, const SoundPlayOptions(emphasis: Emphasis.subtle));
      leafHaptics.play(LeafHapticIntent.menuOpen);
      tick(end: true);
      menu = true;
      final next = await showGeneralDialog<BookTarget>(
        context: context,
        barrierDismissible: true,
        barrierLabel: '关闭脚注',
        barrierColor: const Color(0x230b1a30),
        transitionDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : LeafMotion.floatEnter,
        transitionBuilder: (_, anim, __, child) => FadeTransition(
          opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
          child: child,
        ),
        pageBuilder: (c, _, __) => SafeArea(
          child: CustomSingleChildLayout(
            delegate: _InlineNoteLayout(anchor, MediaQuery.paddingOf(c)),
            child: ValueListenableBuilder(
              valueListenable: _paintedPaper,
              builder: (_, paper, _) => _InlineNoteCard(
                target: target,
                label: label,
                paper: paper ?? _effectivePaper,
                inkColor: bookReaderInk(paper ?? _effectivePaper),
              ),
            ),
          ),
        ),
      );
      menu = false;
      if (!mounted) return;
      leafSound.play(
        next == null ? Cue.close : Cue.select,
        const SoundPlayOptions(emphasis: Emphasis.subtle),
      );
      if (next != null) {
        await openTarget(next, anchor: anchor);
      } else {
        begin();
      }
      return; // A note's anchor can never move the reader behind the overlay.
    }
    if (target.position != null) {
      leafSound.play(
        Cue.navigate,
        const SoundPlayOptions(emphasis: Emphasis.subtle),
      );
      leafHaptics.play(LeafHapticIntent.chapterJump);
      if (sourceStack.length >= 16) sourceStack.removeAt(0);
      sourceStack.add(_visibleOffset);
      await reload(pos: target.position);
    } else if (mounted) {
      leafSound.play(Cue.error, const SoundPlayOptions(emphasis: Emphasis.subtle));
      leafHaptics.play(LeafHapticIntent.actionFailed);
      await message(context, '未找到这条链接的页内位置。');
    }
  }

  Future<void> returnToSource() async {
    if (_returning || loading || menu || phase != Motion.idle) return;
    _returning = true;
    leafSound.play(
      Cue.navigate,
      const SoundPlayOptions(direction: Direction.back, emphasis: Emphasis.subtle),
    );
    try {
      if (_annotationPeek != null) {
        await reload(
          pos: (m['pos'] as int? ?? 0),
          peek: false,
          reflow: error != null,
        );
        if (mounted && !loading && error == null && _annotationPeek == null) {
          if (sourceStack.isNotEmpty) _setState(sourceStack.clear);
        }
      } else if (sourceStack.isNotEmpty) {
        final target = sourceStack.last;
        await reload(pos: target);
        if (mounted &&
            !loading &&
            error == null &&
            _annotationPeek == null &&
            sourceStack.isNotEmpty &&
            sourceStack.last == target) {
          _setState(sourceStack.removeLast);
        }
      }
    } finally {
      _returning = false;
    }
  }

  Future<void> zoom(Uint8List data, {int? pdfPage}) async {
    tick(end: true);
    menu = true;
    await push(
      context,
      CupertinoPageScaffold(
        backgroundColor: CupertinoColors.black,
        child: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: pdfPage == null
                    ? InteractiveViewer(
                        maxScale: 6,
                        child: Image.memory(data, fit: BoxFit.contain),
                      )
                    : _PdfZoomSurface(data, widget.id, pdfPage),
              ),
              icon(
                CupertinoIcons.xmark_circle_fill,
                '关闭',
                () => Navigator.pop(context),
                color: CupertinoColors.white,
                cue: Cue.navigate,
                direction: Direction.back,
              ),
            ],
          ),
        ),
      ),
    );
    menu = false;
    begin();
  }
}
