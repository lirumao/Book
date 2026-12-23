part of '../main.dart';

/// Ephemeral pull preview. It is never persisted into a bookmark record or a
/// page texture; it only describes what one in-flight gesture would change.
class _BookmarkPreview {
  const _BookmarkPreview({
    required this.displacement,
    required this.armed,
    required this.saved,
  });
  final double displacement;
  final bool armed;
  final bool saved;

  @override
  bool operator ==(Object other) =>
      other is _BookmarkPreview &&
      other.displacement == displacement &&
      other.armed == armed &&
      other.saved == saved;

  @override
  int get hashCode => Object.hash(displacement, armed, saved);
}

/// Passive screen-reader marker. Paged readers paint the visible ribbon in
/// Turn and its curl textures; continuous readers retain a viewport marker.
class _SavedBookmarkRibbon extends StatelessWidget {
  const _SavedBookmarkRibbon(this.blue, {required this.paintGlyph});
  final Color blue;
  final bool paintGlyph;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Semantics(
      key: const ValueKey('bookmark-result'),
      label: '本页已有书签',
      excludeSemantics: true,
      child: paintGlyph
          ? _BookmarkGlyph(
              key: const ValueKey('bookmark-confirmation-icon'),
              color: blue,
              filled: true,
            )
          : const SizedBox(
              key: ValueKey('bookmark-confirmation-icon'),
              width: 22,
              height: 26,
            ),
    ),
  );
}

/// Page-local coordinates, shared by flat rendering and curl rasterization.
/// The visible ink's right edge (x=17) aligns with the body's right edge.
double _bookmarkBoxLeft(double bodyWidth, double margin) =>
    (bodyWidth - margin - _bookmarkInkRight)
        .clamp(0.0, max(0.0, bodyWidth - _bookmarkGlyphSize.width))
        .toDouble();

double _bookmarkBoxRight(double bodyWidth, double margin) => max(
  0.0,
  bodyWidth - _bookmarkBoxLeft(bodyWidth, margin) - _bookmarkGlyphSize.width,
);

void _paintPageBookmark(
  Canvas canvas,
  Size body,
  double top,
  Color paper, {
  required double margin,
}) {
  canvas.save();
  canvas.translate(_bookmarkBoxLeft(body.width, margin), top);
  _BookmarkGlyphPainter(
    _bookmarkBlue(paper),
    true,
  ).paint(canvas, _bookmarkGlyphSize);
  canvas.restore();
}

void _paintPageBookmarkPreview(
  Canvas canvas,
  Size body,
  double top,
  Color paper, {
  required double margin,
  required _BookmarkPreview preview,
}) {
  canvas.save();
  canvas.translate(
    _bookmarkBoxLeft(body.width, margin),
    top + max(0.0, preview.displacement) * .28,
  );
  _BookmarkPreviewPainter(
    _bookmarkBlue(paper),
    preview,
  ).paint(canvas, _bookmarkGlyphSize);
  canvas.restore();
}

/// Use one shape for the pull preview and saved bookmark. No platform or
/// icon-font dependency, so the Android release paints the same silhouette.
class _BookmarkGlyph extends StatelessWidget {
  const _BookmarkGlyph({super.key, required this.color, this.filled = false});
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: _bookmarkGlyphSize,
    painter: _BookmarkGlyphPainter(color, filled),
  );
}

class _BookmarkGlyphPainter extends CustomPainter {
  const _BookmarkGlyphPainter(this.color, this.filled);
  final Color color;
  final bool filled;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.save();
    canvas.scale(size.width / 22, size.height / 26);
    canvas.drawPath(
      _bookmarkRibbonPath(),
      Paint()
        ..isAntiAlias = true
        ..color = color
        ..style = filled ? PaintingStyle.fill : PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BookmarkGlyphPainter old) =>
      old.color != color || old.filled != filled;
}

/// One glyph transitions between filled and outlined without stacking a
/// second ribbon: used for both save previews and removal previews.
class _BookmarkPreviewPainter extends CustomPainter {
  const _BookmarkPreviewPainter(this.color, this.preview);
  final Color color;
  final _BookmarkPreview preview;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.save();
    canvas.scale(size.width / 22, size.height / 26);
    final path = _bookmarkRibbonPath();
    final d = max(0.0, preview.displacement);
    if (preview.saved) {
      final t = (d / 32).clamp(0.0, 1.0);
      final fill = 1 - .82 * t;
      final stroke = .92 * t;
      if (fill > .001) {
        canvas.drawPath(
          path,
          Paint()
            ..isAntiAlias = true
            ..color = color.withValues(alpha: fill)
            ..style = PaintingStyle.fill,
        );
      }
      if (stroke > .001) {
        canvas.drawPath(
          path,
          Paint()
            ..isAntiAlias = true
            ..color = color.withValues(alpha: stroke)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round,
        );
      }
    } else {
      final t = (d / 16).clamp(0.0, 1.0);
      if (preview.armed) {
        canvas.drawPath(
          path,
          Paint()
            ..isAntiAlias = true
            ..color = color.withValues(alpha: .14 * t)
            ..style = PaintingStyle.fill,
        );
      }
      final alpha = (preview.armed ? .88 : .58) * t;
      if (alpha > .001) {
        canvas.drawPath(
          path,
          Paint()
            ..isAntiAlias = true
            ..color = color.withValues(alpha: alpha)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BookmarkPreviewPainter old) =>
      old.color != color || old.preview != preview;
}
