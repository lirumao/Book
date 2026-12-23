part of '../main.dart';

extension _ReaderTurn on _Reader {
  bool get idle =>
      !exiting && phase == Motion.idle && !loading && !menu && !_paperPaintBusy;

  bool get _wantsCurl =>
      (settings['mode'] ?? 0) == 0 && !MediaQuery.disableAnimationsOf(context);

  bool _hasCurlPair(int next) {
    final l = layout;
    return shader != null &&
        l != null &&
        _hasCurrentTexture(l, page) &&
        _hasCurrentTexture(l, next);
  }

  void drag(double dx, double dy) {
    if (exiting ||
        loading ||
        _paperPaintBusy ||
        menu ||
        a != null ||
        _pdfSelection != null ||
        (phase != Motion.idle &&
            phase != Motion.tracking &&
            !(phase == Motion.preparing &&
                _gesturePreparing &&
                _releasedTurn == null))) {
      return;
    }
    _bookmarkPullKey.currentState?.cancelPreview();
    delta += dx;
    tilt = (tilt + dy / measured!.height * .32).clamp(-.14, .14);
    if (phase == Motion.idle) {
      if (delta == 0) return;
      dir = delta < 0 ? 1 : -1;
      if (page + dir < 0) {
        if (layout!.windowed) {
          phase = Motion.tracking;
        } else {
          delta = 0;
          return;
        }
      } else if (displayLists.containsKey(page + dir) &&
          (!_wantsCurl || _hasCurlPair(page + dir))) {
        _startTracking();
      } else {
        unawaited(_prepareTurn(fromDrag: true));
      }
    }
    if (phase == Motion.tracking || phase == Motion.preparing) {
      _applyTurnOffset();
    }
  }

  double get _turnProgress => (-dir * delta / measured!.width).clamp(0, 1);

  void _applyTurnOffset() => anim.value = _turnProgress;

  void _startTracking() {
    _turnTextures = _wantsCurl && _hasCurlPair(page + dir);
    phase = Motion.tracking;
    _gesturePreparing = false;
  }

  void _finishDrag(bool go) {
    if (phase == Motion.preparing && _gesturePreparing) {
      if (go) {
        _releasedTurn = true;
      } else {
        reset();
        if (layout != null) _scheduleFrames(layout!, page, epoch);
      }
      return;
    }
    unawaited(settle(go));
  }

  Future<void> settle(
    bool go, {
    RangeDrag? selecting,
    Offset? selectionFinger,
  }) async {
    if (exiting || phase != Motion.tracking) return;
    if (page + dir < 0) {
      if (go && layout!.windowed) {
        await reload(pos: layout!.baseOffset - 1);
      } else {
        reset();
        _scheduleFrames(layout!, page, epoch);
      }
      return;
    }
    final turnGeneration = epoch;
    phase = go ? Motion.settling : Motion.cancelling;
    if (selecting != null) _setState(() {});
    try {
      final noCurl = (settings['mode'] ?? 0) == 0 && !_turnTextures;
      if (noCurl || MediaQuery.disableAnimationsOf(context)) {
        anim.value = go ? 1 : 0;
      } else {
        final remaining = go ? 1 - anim.value : anim.value;
        await anim
            .animateTo(
              go ? 1 : 0,
              curve: Curves.easeOutCubic,
              duration: Duration(
                milliseconds:
                    (65 + remaining * (settings['mode'] == 1 ? 120 : 285))
                        .round(),
              ),
            )
            .orCancel;
      }
    } on TickerCanceled {
      return;
    }
    if (!mounted || exiting || epoch != turnGeneration) return;
    phase = go ? Motion.commit : Motion.restore;
    if (go) {
      leafSound.play(
        Cue.navigate,
        SoundPlayOptions(
          emphasis: Emphasis.subtle,
          direction: dir > 0 ? Direction.forward : Direction.back,
        ),
      );
      leafHaptics.play(LeafHapticIntent.pageTurn);
      tick(end: true);
      final next = page + dir;
      final p = layout!.starts[next];
      final l = layout!;
      final temporary = _annotationPeek != null;
      // At p=1 the target is already displayed by the curl; commit its
      // stable index and animation reset together with no async old-page gap.
      _setState(() {
        page = next;
        if (selecting != null && a != null) {
          _selectionPage = next;
          _selectionCrossedLeaf = true;
        }
        _annotationPeek = temporary ? p : null;
        if (!temporary) {
          m['pos'] = p;
          m['turns'] = (m['turns'] ?? 0) + 1;
        }
        epoch++;
        phase = Motion.idle;
        anim.value = 0;
        delta = 0;
        tilt = 0;
      });
      _pruneFrames(l);
      final finger = _selectionCurlFinger ?? selectionFinger;
      if (selecting != null && finger != null && a != null) {
        _extendSelection(finger, movementOverride: selecting, arrival: dir);
      }
      if (!temporary) {
        if (widget.previewOnly) {
          widget.onPreviewAnchor?.call(p);
        } else {
          rememberQuote();
          queueProgress();
        }
      }
      begin();
      warm(l);
      _scheduleFrames(l, next, epoch);
    } else {
      reset();
      if (layout != null) _scheduleFrames(layout!, page, epoch);
    }
    tilt = 0;
  }

  Future<void> turn(int direction) async {
    if (!idle || a != null || (direction != -1 && direction != 1)) return;
    _bookmarkPullKey.currentState?.cancelPreview();
    if (page + direction < 0) {
      if (layout!.windowed) await reload(pos: layout!.baseOffset - 1);
      return;
    }
    dir = direction;
    await _prepareTurn(fromDrag: false);
  }

  Future<void> _prepareTurn({
    required bool fromDrag,
    RangeDrag? selecting,
  }) async {
    _bookmarkPullKey.currentState?.cancelPreview();
    final next = page + dir, l = layout!, token = epoch, request = ++_request;
    phase = Motion.preparing;
    _gesturePreparing = fromDrag;
    _releasedTurn = null;
    bool valid() =>
        mounted &&
        !exiting &&
        foreground &&
        epoch == token &&
        _request == request &&
        (selecting == null || identical(rangeDrag, selecting)) &&
        phase == Motion.preparing;
    try {
      await l.ensurePage(next, valid);
      if (!valid()) return;
      if (!l.isSealed(next)) {
        reset();
        return;
      }
      await render(l, next, token);
      if (!valid()) return;
      if (!displayLists.containsKey(next)) {
        reset();
        return;
      }
      if (_wantsCurl && !_hasCurlPair(next)) {
        final pinned = {page, next};
        await _shaderReady;
        if (!valid()) return;
        if (shader != null) {
          try {
            await _texture(
              l,
              page,
              token,
              pinned: pinned,
              required: true,
              priority: 0,
            );
            if (!valid()) return;
            await _texture(
              l,
              next,
              token,
              pinned: pinned,
              required: true,
              priority: 0,
            );
            if (!valid()) return;
            // If an in-flight speculative job completed without storing due to
            // cache pressure, retry once as a required request while live.
            if (!_hasCurrentTexture(l, page)) {
              await _texture(
                l,
                page,
                token,
                pinned: pinned,
                required: true,
                priority: 0,
              );
            }
            if (!valid()) return;
            if (!_hasCurrentTexture(l, next)) {
              await _texture(
                l,
                next,
                token,
                pinned: pinned,
                required: true,
                priority: 0,
              );
            }
          } catch (_) {
            // Texture or shader failure does not block static page navigation.
          }
        }
        if (!valid()) return;
      }
      _startTracking();
      if (fromDrag) _applyTurnOffset();
      if (selecting != null) {
        await settle(
          true,
          selecting: selecting,
          selectionFinger: _selectionCurlFinger,
        );
      } else if (!fromDrag || _releasedTurn == true) {
        unawaited(settle(true));
      }
      _releasedTurn = null;
    } catch (_) {
      if (valid()) reset();
    }
  }
}
