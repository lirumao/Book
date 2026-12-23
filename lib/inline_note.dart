part of 'main.dart';

/// Keep the card beside the tapped marker while allowing it to fit narrow
/// phones, landscape, a notch, and long note text.
class _InlineNoteLayout extends SingleChildLayoutDelegate {
  const _InlineNoteLayout(this.anchor, this.inset);
  final Offset? anchor;
  final EdgeInsets inset;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints outer) {
    final width = min(380.0, max(1.0, outer.maxWidth - 48));
    return BoxConstraints(
      minWidth: width,
      maxWidth: width,
      maxHeight: max(1.0, min(310.0, outer.maxHeight * .45)),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size child) {
    final pin = anchor == null
        ? size.center(Offset.zero)
        : anchor! - Offset(inset.left, inset.top);
    final maxLeft = max(16.0, size.width - child.width - 16);
    final x = (pin.dx - child.width * .5).clamp(16.0, maxLeft);
    final below = pin.dy + 18;
    final above = pin.dy - child.height - 18;
    final y = below + child.height <= size.height - 12 ? below : above;
    return Offset(x, y.clamp(12.0, max(12.0, size.height - child.height - 12)));
  }

  @override
  bool shouldRelayout(_InlineNoteLayout old) =>
      old.anchor != anchor || old.inset != inset;
}

class _InlineNoteCard extends StatelessWidget {
  const _InlineNoteCard({
    required this.target,
    this.label,
    this.paper,
    this.inkColor,
  });
  final BookTarget target;
  final String? label;
  final Color? paper, inkColor;

  @override
  Widget build(BuildContext context) {
    final body = target.note?.trim() ?? '';
    final marker = label?.trim();
    final title = marker != null && marker.length < 7 && marker.isNotEmpty
        ? '注释 $marker'
        : '注释';
    final page = paper ?? CupertinoColors.systemBackground.resolveFrom(context);
    final dark = page.computeLuminance() < .32;
    final material = _ReaderFloatingStyle(dark);
    final ink = inkColor ?? material.foreground;
    final linkColor = material.link;
    return ReaderGlassSurface(
      dark: dark,
      radius: LeafRadius.floating,
      role: ReaderGlassRole.footnote,
      paper: page,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(15, 2, 7, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      color: ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size.square(44),
                  onPressed: () => Navigator.pop(context),
                  child: LeafIcon(
                    LeafSymbol.close,
                    size: LeafIconMetrics.auxiliary,
                    color: linkColor,
                    semanticLabel: '关闭注释',
                  ),
                ),
              ],
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(right: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      body.isEmpty ? '这条注释没有可显示的正文。' : body,
                      style: TextStyle(fontSize: 16, height: 1.56, color: ink),
                    ),
                    for (final (text, destination) in target.noteLinks)
                      CupertinoButton(
                        padding: const EdgeInsets.only(top: 9),
                        onPressed: () => Navigator.pop(context, destination),
                        child: Text(
                          text,
                          style: TextStyle(fontSize: 14, color: linkColor),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
