part of '../main.dart';

class _BookmarkPullView extends StatefulWidget {
  const _BookmarkPullView({
    super.key,
    required this.active,
    required this.continuous,
    required this.onToggle,
    required this.position,
    required this.saved,
    required this.tint,
    required this.ribbonTop,
    required this.ribbonRight,
    required this.preview,
    required this.child,
  });
  final bool Function() active;
  final bool continuous;
  final bool Function() onToggle;
  final int Function() position;
  final bool Function() saved;
  final Color tint;
  final double ribbonTop;
  final double ribbonRight;
  final ValueNotifier<_BookmarkPreview?> preview;
  final Widget child;

  @override
  State<_BookmarkPullView> createState() => _BookmarkPullViewState();
}

class _BookmarkPullViewState extends State<_BookmarkPullView>
    with SingleTickerProviderStateMixin {
  late final _return = AnimationController.unbounded(vsync: this);
  int? _position;
  bool _armed = false, _hapticFired = false;
  bool _startSaved = false, _previewActive = false, _animatingOut = false;

  @override
  void initState() {
    super.initState();
    _return.addListener(_publishPreview);
  }

  void _publishPreview() {
    widget.preview.value = _previewActive
        ? _BookmarkPreview(
            displacement: max(0.0, _return.value),
            armed: _armed,
            saved: _startSaved,
          )
        : null;
  }

  void _clearPreview() {
    _previewActive = false;
    _animatingOut = false;
    widget.preview.value = null;
  }

  void cancelPreview() {
    if (_position == null && !_previewActive) return;
    _animatingOut = false;
    _return.stop();
    _return.value = 0;
    _position = null;
    _armed = _hapticFired = false;
    _clearPreview();
  }

  void _begin() {
    if (!widget.active()) return;
    _animatingOut = false;
    _return.stop();
    _return.value = 0;
    _position = widget.position();
    _armed = _hapticFired = false;
    _startSaved = widget.saved();
    _previewActive = true;
    _publishPreview();
  }

  void _travel(Offset delta) {
    if (_position == null) return;
    if (!widget.active() ||
        widget.position() != _position ||
        widget.saved() != _startSaved) {
      cancelPreview();
      return;
    }
    final armed = _armed
        ? delta.dy >= BookmarkPullCurve.retreat
        : delta.dy >= BookmarkPullCurve.threshold;
    if (armed && !_hapticFired) {
      _hapticFired = true;
      leafHaptics.play(LeafHapticIntent.bookmarkThreshold);
    }
    _armed = armed;
    _return.value = BookmarkPullCurve.displacement(delta.dy);
    _publishPreview();
  }

  void _animateOut() {
    if (MediaQuery.disableAnimationsOf(context) || _return.value < .5) {
      _return.stop();
      _return.value = 0;
      _clearPreview();
      return;
    }
    _animatingOut = true;
    unawaited(
      _return
          .animateWith(
            SpringSimulation(
              const SpringDescription(mass: 1, stiffness: 415, damping: 40),
              _return.value,
              0,
              0,
              snapToEnd: true,
            ),
          )
          .orCancel
          .then<void>((_) {
            if (!mounted || !_animatingOut) return;
            _return.value = 0;
            _clearPreview();
          }, onError: (Object _, StackTrace __) {}),
    );
  }

  void _finish(bool commit) {
    if (_position == null) return;
    final live =
        widget.active() &&
        widget.position() == _position &&
        widget.saved() == _startSaved;
    final save = commit && _armed && live;
    final wasSaved = _startSaved;
    _position = null;
    _armed = _hapticFired = false;
    if (!live) {
      _clearPreview();
      return;
    }
    if (save) {
      final changed = widget.onToggle();
      if (!mounted) return;
      if (changed) {
        if (!wasSaved) {
          // The persisted page now owns the filled ribbon.
          _return.stop();
          _return.value = 0;
          _clearPreview();
        } else {
          // Removal confirmed: collapse the outline away without success copy.
          _startSaved = false;
          _previewActive = true;
          _publishPreview();
          _animateOut();
        }
        return;
      }
      // Persistence failed: restore whichever true state the page had.
    }
    _previewActive = true;
    _publishPreview();
    _animateOut();
  }

  @override
  void dispose() {
    _return.removeListener(_publishPreview);
    _return.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      RawGestureDetector(
        gestures: {
          if (widget.continuous)
            _BookmarkTwoFingerGesture:
                GestureRecognizerFactoryWithHandlers<_BookmarkTwoFingerGesture>(
                  _BookmarkTwoFingerGesture.new,
                  (gesture) {
                    gesture.enabled = widget.active;
                    gesture.onStart = _begin;
                    gesture.onUpdate = _travel;
                    gesture.onEnd = _finish;
                  },
                )
          else
            _BookmarkPageGesture:
                GestureRecognizerFactoryWithHandlers<_BookmarkPageGesture>(
                  _BookmarkPageGesture.new,
                  (gesture) {
                    gesture.enabled = widget.active;
                    gesture.onStart = _begin;
                    gesture.onUpdate = _travel;
                    gesture.onEnd = _finish;
                  },
                ),
        },
        child: widget.child,
      ),
      if (widget.continuous)
        Positioned(
          right: widget.ribbonRight,
          top: widget.ribbonTop,
          child: IgnorePointer(
            child: ValueListenableBuilder<_BookmarkPreview?>(
              valueListenable: widget.preview,
              builder: (context, preview, _) {
                if (preview == null) return const SizedBox.shrink();
                return Transform.translate(
                  offset: Offset(0, max(0.0, preview.displacement) * .28),
                  child: CustomPaint(
                    key: const ValueKey('bookmark-pull-cue'),
                    size: _bookmarkGlyphSize,
                    painter: _BookmarkPreviewPainter(widget.tint, preview),
                  ),
                );
              },
            ),
          ),
        ),
    ],
  );
}

class _BookmarkPane extends StatefulWidget {
  const _BookmarkPane({
    required this.book,
    required this.identity,
    required this.record,
    required this.open,
    required this.remove,
  });
  final Book book;
  final String identity;
  final RowData record;
  final ValueChanged<int> open;
  final bool Function(Set<Object>) remove;

  @override
  State<_BookmarkPane> createState() => _BookmarkPaneState();
}

class _BookmarkPaneState extends State<_BookmarkPane> {
  bool editing = false;
  final selected = <Object>{};

  String _day(Object? stamp) {
    if (stamp is! int || stamp.abs() > 8640000000000000) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(stamp);
    return '${d.year} 年 ${d.month} 月 ${d.day} 日';
  }

  @override
  Widget build(BuildContext context) {
    final book = widget.book;
    final rows =
        ReaderBookmark.rows(widget.record)
            .whereType<Map>()
            .map(
              (row) =>
                  (row, ReaderBookmark.resolve(book, widget.identity, row)),
            )
            .toList()
          ..sort((a, b) => (a.$2 ?? (1 << 32)).compareTo(b.$2 ?? (1 << 32)));
    if (rows.isEmpty) {
      return Center(
        child: Text(
          '尚无书签\n翻页模式向下拉，连续滚动用两指下拉',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: CupertinoColors.secondaryLabel.resolveFrom(context),
          ),
        ),
      );
    }
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (editing)
              CupertinoButton(
                onPressed: selected.isEmpty
                    ? null
                    : () {
                        leafSound.play(
                          Cue.close,
                          const SoundPlayOptions(emphasis: Emphasis.subtle),
                        );
                        if (widget.remove(selected)) {
                          leafHaptics.play(LeafHapticIntent.bookmarkRemove);
                          setState(selected.clear);
                        }
                      },
                child: const Text('删除所选'),
              ),
            CupertinoButton(
              onPressed: () {
                leafSound.play(
                  editing ? Cue.select : Cue.tap,
                  const SoundPlayOptions(emphasis: Emphasis.subtle),
                );
                leafHaptics.play(LeafHapticIntent.buttonTap);
                setState(() {
                  editing = !editing;
                  selected.clear();
                });
              },
              child: Text(editing ? '完成管理' : '管理'),
            ),
          ],
        ),
        Expanded(
          child: ListView.builder(
            itemCount: rows.length,
            itemBuilder: (context, i) {
              final (item, at) = rows[i];
              final stored = item['offset'] is int ? item['offset'] as int : 0;
              final position = at ?? stored;
              final chapter = book.pdf > 0
                  ? '第 ${position + 1} 页'
                  : chapterAt(book.navigation, position);
              final quote = item['after'] is String
                  ? (item['after'] as String)
                        .replaceAll(RegExp(r'\s+'), ' ')
                        .trim()
                  : '';
              final percent = book.length > 0
                  ? ((position * 100 / book.length).clamp(
                      0,
                      100,
                    )).toStringAsFixed(0)
                  : '0';
              final meta = at == null
                  ? '原文位置待核验'
                  : [
                      _day(item['created']),
                      '位置 $percent%',
                    ].where((s) => s.isNotEmpty).join(' · ');
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    if (editing)
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () {
                          leafSound.play(
                            Cue.toggle,
                            const SoundPlayOptions(emphasis: Emphasis.subtle),
                          );
                          leafHaptics.play(LeafHapticIntent.optionToggle);
                          setState(() {
                            if (!selected.add(item)) selected.remove(item);
                          });
                        },
                        child: Icon(
                          selected.contains(item)
                              ? CupertinoIcons.check_mark_circled_solid
                              : CupertinoIcons.circle,
                          size: 20,
                        ),
                      ),
                    Expanded(
                      child: CupertinoButton(
                        padding: const EdgeInsets.symmetric(
                          vertical: 8,
                          horizontal: 4,
                        ),
                        onPressed: editing
                            ? () => setState(() {
                                if (!selected.add(item)) selected.remove(item);
                              })
                            : at == null
                            ? null
                            : () {
                                leafHaptics.play(
                                  LeafHapticIntent.chapterJump,
                                );
                                widget.open(at);
                              },
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                chapter,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: CupertinoColors.label.resolveFrom(
                                    context,
                                  ),
                                ),
                              ),
                            ),
                            if (quote.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 5),
                                child: Text(
                                  quote,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: CupertinoColors.secondaryLabel
                                        .resolveFrom(context),
                                  ),
                                ),
                              ),
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                meta,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: CupertinoColors.secondaryLabel
                                      .resolveFrom(context),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (!editing)
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () {
                          leafSound.play(
                            Cue.close,
                            const SoundPlayOptions(emphasis: Emphasis.subtle),
                          );
                          if (widget.remove({item})) {
                            leafHaptics.play(LeafHapticIntent.bookmarkRemove);
                            setState(() {});
                          }
                        },
                        child: const Icon(
                          CupertinoIcons.minus_circle,
                          semanticLabel: '删除这条书签',
                          size: 18,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
