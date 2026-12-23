part of 'main.dart';

enum _AnnotationMenu { actions, palette }

class _ReaderFloatingStyle {
  const _ReaderFloatingStyle(this.dark);
  final bool dark;
  Color get foreground => Color(dark ? 0xfff5f5f7 : 0xff19191b);
  Color get destructive => Color(dark ? 0xffffb4ad : 0xff561618);
  Color get link => dark ? const Color(0xffa6caff) : LeafColors.accent;
  Color get tint => Color(dark ? 0xff272930 : 0xfff7f7f8);
}

class _SelectionMenuLayout extends SingleChildLayoutDelegate {
  const _SelectionMenuLayout(this.anchor, this.width);
  final Rect anchor;
  final double width;
  static const _gap = 14.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) {
    final w = min(width, max(1.0, c.maxWidth - 2 * LeafSpacing.xs));
    final above = anchor.top - _gap - LeafSpacing.xs;
    final below = c.maxHeight - anchor.bottom - _gap - LeafSpacing.xs;
    final room = max(above, below);
    // Keep every normal popup outside the selected text. A long selection
    // may fill the viewport; in that case use the nearest edge and a
    // scrollable full-height limit rather than dropping its actions.
    final full = max(1.0, c.maxHeight - 2 * LeafSpacing.xs);
    return BoxConstraints(
      minWidth: w,
      maxWidth: w,
      maxHeight: room >= LeafSpacing.target ? min(full, room) : full,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size child) {
    final safeBottom = max(
      LeafSpacing.xs,
      size.height - child.height - LeafSpacing.xs,
    );
    final above = anchor.top - child.height - _gap;
    final below = anchor.bottom + _gap;
    final y = above >= LeafSpacing.xs
        ? above
        : below <= safeBottom
        ? below
        : anchor.top > size.height - anchor.bottom
        ? LeafSpacing.xs
        : safeBottom;
    final x = (anchor.center.dx - child.width / 2).clamp(
      LeafSpacing.xs,
      max(LeafSpacing.xs, size.width - child.width - LeafSpacing.xs),
    );
    return Offset(x.toDouble(), y.toDouble());
  }

  @override
  bool shouldRelayout(_SelectionMenuLayout old) =>
      old.anchor != anchor || old.width != width;
}

/// Returns the new note only on an explicit save. The controller lives with
/// the dialog state so it cannot be disposed during the route's exit frame.
class _ReaderNoteEditor extends StatefulWidget {
  const _ReaderNoteEditor(
    GlobalKey? _,
    this.quote,
    this.original,
    this.dark, {
    this.paper,
  });
  final String quote, original;
  final bool dark;
  final Color? paper;
  @override
  State<_ReaderNoteEditor> createState() => _ReaderNoteEditorState();
}

class _ReaderNoteEditorState extends State<_ReaderNoteEditor> {
  late final controller = TextEditingController(text: widget.original);
  late String lastText = widget.original;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.dark;
    final ink = _ReaderFloatingStyle(dark).foreground;
    final color = _ReaderFloatingStyle(dark).link;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 10, 18, bottom + 10),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: ReaderGlassSurface(
              dark: dark,
              radius: LeafRadius.editor,
              role: ReaderGlassRole.editor,
              paper: widget.paper,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(17, 8, 17, 16),
                child: CupertinoTheme(
                  data: CupertinoThemeData(
                    brightness: dark ? Brightness.dark : Brightness.light,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          CupertinoButton(
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            onPressed: () => Navigator.pop(context),
                            child: Text(
                              '取消',
                              style: TextStyle(color: color, fontSize: 14),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              widget.original.isEmpty ? '添加笔记' : '编辑笔记',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: ink,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          CupertinoButton(
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            onPressed: () =>
                                Navigator.pop(context, controller.text.trim()),
                            child: Text(
                              '保存',
                              style: TextStyle(
                                color: color,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(6, 2, 6, 12),
                        child: Text(
                          widget.quote,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: ink.withValues(alpha: .76),
                            fontSize: 14,
                            height: 1.4,
                          ),
                        ),
                      ),
                      CupertinoTextField(
                        controller: controller,
                        autofocus: true,
                        placeholder: '写下你的想法',
                        minLines: 3,
                        maxLines: 5,
                        onChanged: (value) {
                          leafSound.typing(lastText, value, multiline: true);
                          lastText = value;
                        },
                        padding: const EdgeInsets.all(11),
                        style: TextStyle(
                          color: ink,
                          fontSize: 16,
                          height: 1.45,
                        ),
                        decoration: BoxDecoration(
                          color: dark
                              ? const Color(0x5c000000)
                              : const Color(0x0a081624),
                          borderRadius: BorderRadius.circular(12),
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
    );
  }
}

class _ReaderSearchField extends StatefulWidget {
  const _ReaderSearchField({
    required this.initialSearch,
    required this.onChanged,
  });
  final String initialSearch;
  final ValueChanged<String> onChanged;
  @override
  State<_ReaderSearchField> createState() => _ReaderSearchFieldState();
}

class _ReaderSearchFieldState extends State<_ReaderSearchField> {
  late final _controller = TextEditingController(text: widget.initialSearch);
  late String lastText = widget.initialSearch;
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CupertinoSearchTextField(
    controller: _controller,
    autofocus: true,
    onChanged: (value) {
      leafSound.typing(lastText, value);
      lastText = value;
      widget.onChanged(value);
    },
  );
}
