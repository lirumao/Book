part of '../main.dart';

enum _CopyPhase { ready, copied, failed }

/// Success belongs to this quote, not to the page or a transient system toast.
class _QuoteCopy extends StatefulWidget {
  const _QuoteCopy({
    required this.quote,
    this.note = '',
    this.compact = false,
    super.key,
  });
  final String quote;
  final String note;
  final bool compact;

  @override
  State<_QuoteCopy> createState() => _QuoteCopyState();
}

class _QuoteCopyState extends State<_QuoteCopy> {
  _CopyPhase _phase = _CopyPhase.ready;
  Timer? _reset;
  bool _writing = false;
  bool _copiedNote = false;

  bool get _hasQuote => widget.quote.trim().isNotEmpty;
  bool get _hasNote => widget.note.trim().isNotEmpty;
  bool get _hasOptions => _hasQuote && _hasNote;

  Future<void> _copy() async {
    if (_writing || _phase == _CopyPhase.copied || !(_hasQuote || _hasNote))
      return;
    _writing = true;
    try {
      var note = !_hasQuote;
      if (_hasOptions) {
        final action = await _noteContextMenu(context, const ['复制原文', '复制笔记']);
        if (!mounted || action == null) return;
        note = action == 1;
      }
      var result = _CopyPhase.copied;
      try {
        await Clipboard.setData(
          ClipboardData(text: note ? widget.note : widget.quote),
        );
      } on PlatformException {
        result = _CopyPhase.failed;
      } on MissingPluginException {
        result = _CopyPhase.failed;
      }
      if (!mounted) return;
      _reset?.cancel();
      setState(() {
        _phase = result;
        _copiedNote = note;
      });
      if (result == _CopyPhase.copied) {
        _reset = Timer(const Duration(milliseconds: 1600), () {
          if (mounted) setState(() => _phase = _CopyPhase.ready);
        });
      }
    } finally {
      _writing = false;
    }
  }

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (glyph, text, spoken) = switch (_phase) {
      _CopyPhase.ready when _hasOptions => (
        CupertinoIcons.ellipsis,
        '复制',
        '复制选项',
      ),
      _CopyPhase.ready when _hasNote => (
        CupertinoIcons.square_on_square,
        '复制',
        '复制笔记',
      ),
      _CopyPhase.ready => (
        CupertinoIcons.square_on_square,
        '复制',
        '复制原文',
      ),
      _CopyPhase.copied => (
        CupertinoIcons.check_mark,
        '已复制',
        _copiedNote ? '已复制笔记' : '已复制原文',
      ),
      _CopyPhase.failed => (CupertinoIcons.arrow_clockwise, '重试', '复制失败，点按重试'),
    };
    final copyGlyph =
        widget.compact && _phase == _CopyPhase.ready && !_hasOptions;
    final quiet =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    final enabled = _hasQuote || _hasNote;
    final content = AnimatedSwitcher(
      duration: quiet ? Duration.zero : LeafMotion.floatEnter,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, value) => FadeTransition(
        opacity: value,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, .16),
            end: Offset.zero,
          ).animate(value),
          child: child,
        ),
      ),
      child: Row(
        key: ValueKey(_phase),
        mainAxisSize: MainAxisSize.min,
        children: [
          if (copyGlyph)
            LeafGlyphIcon(
              LeafGlyph.copy,
              size: 22,
              color: LeafColors.brand.resolveFrom(context),
            )
          else
            Icon(glyph, size: widget.compact ? 19 : 15),
          if (!widget.compact) ...[
            const SizedBox(width: 5),
            Text(text, style: const TextStyle(fontSize: 14)),
          ],
        ],
      ),
    );
    return Semantics(
      container: true,
      liveRegion: _phase != _CopyPhase.ready,
      button: true,
      enabled: enabled,
      label: spoken,
      onTap: enabled
        ? () {
            leafSound.play(
              Cue.success,
              const SoundPlayOptions(emphasis: Emphasis.subtle),
            );
            _copy();
          }
        : null,
      child: ExcludeSemantics(
        child: CupertinoButton(
          onPressed: enabled
              ? () {
                  leafSound.play(
                    Cue.success,
                    const SoundPlayOptions(emphasis: Emphasis.subtle),
                  );
                  _copy();
                }
              : null,
          foregroundColor: widget.compact
              ? LeafColors.brand.resolveFrom(context)
              : null,
          minimumSize: const Size.square(44),
          padding: widget.compact
              ? EdgeInsets.zero
              : const EdgeInsets.symmetric(horizontal: 9),
          child: widget.compact
              ? SizedBox.square(
                  dimension: 24,
                  child: Center(child: content),
                )
              : Stack(
                  alignment: Alignment.center,
                  children: [
                    // Reserve up to three scaled glyphs to avoid moving adjacent actions.
                    SizedBox(
                      width:
                          21 + 3 * MediaQuery.textScalerOf(context).scale(14),
                    ),
                    content,
                  ],
                ),
        ),
      ),
    );
  }
}

/// An annotation menu grows from the actual ellipsis, not the bottom of the
/// screen. The existing scrollable action sheet is retained for large type,
/// keyboards and compact windows.
Future<int?> _noteContextMenu(BuildContext trigger, List<String> actions) {
  final mq = MediaQuery.of(trigger);
  final render = trigger.findRenderObject();
  if (render is! RenderBox ||
      !render.attached ||
      mq.size.width < 320 ||
      mq.size.height < 480 ||
      mq.textScaler.scale(16) > 22 ||
      mq.viewInsets.bottom != 0 ||
      mq.accessibleNavigation) {
    return choices(trigger, actions, danger: 3);
  }
  final overlay = Navigator.of(trigger, rootNavigator: true).overlay;
  final space = overlay?.context.findRenderObject();
  if (space is! RenderBox) return choices(trigger, actions, danger: 3);
  final anchor =
      render.localToGlobal(Offset.zero, ancestor: space) & render.size;
  return showGeneralDialog<int>(
    context: trigger,
    barrierDismissible: true,
    barrierLabel: '关闭标记操作',
    barrierColor: const Color(0x2d101824),
    transitionDuration: mq.disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 170),
    // Animate just the small panel. The route animates the barrier separately.
    transitionBuilder: (_, __, ___, child) => child,
    pageBuilder: (ctx, animation, _) {
      final theme = MediaQuery.of(ctx);
      final safe = theme.viewPadding;
      const margin = 10.0, gap = 4.0;
      return LayoutBuilder(
        builder: (context, bounds) {
          final width = min(
            246.0,
            max(0.0, bounds.maxWidth - safe.horizontal - margin * 2),
          );
          final xmin = safe.left + margin;
          final xmax = max(xmin, bounds.maxWidth - safe.right - margin - width);
          final left = (anchor.right - width).clamp(xmin, xmax).toDouble();
          final top = safe.top + margin;
          final bottom = max(
            top,
            bounds.maxHeight -
                max(safe.bottom, theme.viewInsets.bottom) -
                margin,
          );
          final above = max(0.0, min(anchor.top - gap, bottom) - top);
          final below = max(0.0, bottom - max(anchor.bottom + gap, top));
          final up = below < 48 * actions.length + 8 && above > below;
          final pivotX = width <= 0
              ? 1.0
              : ((anchor.center.dx - left) * 2 / width - 1)
                    .clamp(-1.0, 1.0)
                    .toDouble();
          final ease = animation.drive(CurveTween(curve: Curves.easeOutCubic));
          return Stack(
            children: [
              Positioned(
                left: left,
                width: width,
                top: up ? null : bottom - below,
                bottom: up ? bounds.maxHeight - (top + above) : null,
                child: FadeTransition(
                  opacity: ease,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: .92, end: 1).animate(ease),
                    alignment: Alignment(pivotX, up ? 1 : -1),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: up ? above : below,
                      ),
                      child: Semantics(
                        scopesRoute: true,
                        namesRoute: true,
                        explicitChildNodes: true,
                        label: '标记操作',
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: LeafColors.surface.resolveFrom(ctx),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: LeafColors.border.resolveFrom(ctx),
                              width: .5,
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x24000000),
                                blurRadius: 20,
                                offset: Offset(0, 5),
                              ),
                            ],
                          ),
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (var i = 0; i < actions.length; i++)
                                  SizedBox(
                                    width: double.infinity,
                                    child: CupertinoButton(
                                      alignment:
                                          AlignmentDirectional.centerStart,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 10,
                                      ),
                                      minimumSize: const Size(0, 48),
                                      onPressed: () => Navigator.pop(ctx, i),
                                      child: Text(
                                        actions[i],
                                        style: TextStyle(
                                          fontSize: 16,
                                          color:
                                              (i == 3
                                                      ? LeafColors.destructive
                                                      : LeafColors.foreground)
                                                  .resolveFrom(ctx),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}

/// In-reader annotation dashboard. Opening a row delegates to Reader's
