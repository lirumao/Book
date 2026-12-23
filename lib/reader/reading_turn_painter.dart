part of '../main.dart';

typedef _BookmarkTextureState = (bool, double, double);

enum Motion { idle, preparing, tracking, settling, cancelling, commit, restore }

int _readerPaperEdgePixels(double inset, double scale) =>
    max(0, (inset * scale).round());

class Turn extends CustomPainter {
  final ui.Image? current;
  final ui.Image? other;
  final ui.FragmentShader? shader;
  final double p, tilt;
  final bool prev, fade;
  final bool scroll, waiting;
  final Color paper;
  final ui.Picture? flat, flatOther;
  final double rasterScaleX, rasterScaleY;
  final EdgeInsets paperInsets;
  final bool currentBookmark, otherBookmark;
  final double bookmarkTop, bookmarkMargin;
  final _BookmarkPreview? bookmarkPreview;
  Turn(
    this.current,
    this.other,
    this.shader,
    this.p,
    this.tilt,
    this.prev,
    this.fade,
    this.paper, {
    this.scroll = false,
    this.waiting = false,
    this.flat,
    this.flatOther,
    this.rasterScaleX = 1,
    this.rasterScaleY = 1,
    this.paperInsets = EdgeInsets.zero,
    this.currentBookmark = false,
    this.otherBookmark = false,
    this.bookmarkTop = _bookmarkHeaderTop,
    this.bookmarkMargin = 24,
    this.bookmarkPreview,
  });
  @override
  void paint(Canvas c, Size s) {
    if (s.isEmpty) return;
    final sheetRect = Offset.zero & s;
    final body = paperInsets.deflateRect(sheetRect);
    if (body.isEmpty) return;
    final textureBodyHeight = max(1, (body.height * rasterScaleY).round());
    final topPixels = _readerPaperEdgePixels(paperInsets.top, rasterScaleY);
    final bottomPixels = _readerPaperEdgePixels(
      paperInsets.bottom,
      rasterScaleY,
    );
    final sheetPixels = textureBodyHeight + topPixels + bottomPixels;

    void draw(ui.Image img, double alpha) {
      // Raster rounding must not move the text relative to the old safe
      // viewport. Extra pixels can extend half a pixel outside the sheet.
      final padded = img.height == sheetPixels;
      final target = paperInsets == EdgeInsets.zero
          ? sheetRect
          : padded
          ? Rect.fromLTWH(
              0,
              body.top - topPixels / rasterScaleY,
              s.width,
              img.height / rasterScaleY,
            )
          : body;
      c.save();
      c.clipRect(sheetRect);
      c.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        target,
        Paint()
          ..filterQuality = FilterQuality.none
          ..color = Color.fromRGBO(255, 255, 255, alpha),
      );
      c.restore();
    }

    void drawPage(
      ui.Picture? picture,
      ui.Image? image,
      bool bookmark, {
      bool preview = false,
    }) {
      // Raster and flat paths share the same body origin. The idle paper is
      // opaque without introducing a separate layer over the curved bands.
      c.drawRect(sheetRect, Paint()..color = paper);
      if (picture == null) {
        if (image != null) draw(image, 1);
      } else {
        c.save();
        c.clipRect(body);
        c.translate(body.left, body.top);
        c.scale(1 / rasterScaleX, 1 / rasterScaleY);
        c.drawPicture(picture);
        c.restore();
      }
      if (preview && bookmarkPreview != null) {
        c.save();
        c.clipRect(body);
        c.translate(body.left, body.top);
        _paintPageBookmarkPreview(
          c,
          body.size,
          bookmarkTop,
          paper,
          margin: bookmarkMargin,
          preview: bookmarkPreview!,
        );
        c.restore();
      } else if (bookmark && (picture != null || image == null)) {
        // In the flat path the mark is painted on the page itself. In the
        // raster path it is already inside the image sampled by the shader.
        c.save();
        c.clipRect(body);
        c.translate(body.left, body.top);
        _paintPageBookmark(
          c,
          body.size,
          bookmarkTop,
          paper,
          margin: bookmarkMargin,
        );
        c.restore();
      }
    }

    if (waiting && p > 0) {
      // The only valid content is still this page. A narrow edge shadow
      // follows the finger while the target prepares, without blank/fake text.
      drawPage(flat, current, currentBookmark);
      final width = min(24.0, s.width * .06) * p;
      final edge = scroll
          ? Rect.fromLTWH(0, prev ? 0 : s.height - width, s.width, width)
          : Rect.fromLTWH(prev ? 0 : s.width - width, 0, width, s.height);
      final edgeStart = scroll
          ? (prev ? edge.topCenter : edge.bottomCenter)
          : (prev ? edge.centerLeft : edge.centerRight);
      final edgeEnd = scroll
          ? (prev ? edge.bottomCenter : edge.topCenter)
          : (prev ? edge.centerRight : edge.centerLeft);
      c.drawRect(
        edge,
        Paint()
          ..shader = ui.Gradient.linear(edgeStart, edgeEnd, [
            Color.fromRGBO(0, 0, 0, .18 * p),
            const Color(0x00000000),
          ]),
      );
      return;
    }
    if ((other == null && flatOther == null) || p <= 0) {
      drawPage(
        flat,
        current,
        currentBookmark,
        preview: !scroll && bookmarkPreview != null,
      );
      return;
    }
    if (p >= 1) {
      drawPage(flatOther, other, otherBookmark);
      return;
    }
    final base = current, target = other;
    if (scroll) {
      final direction = prev ? -1.0 : 1.0;
      c.save();
      c.clipRect(Offset.zero & s);
      c.translate(0, -direction * p * s.height);
      drawPage(flat, base, currentBookmark);
      c.translate(0, direction * s.height);
      drawPage(flatOther, target, otherBookmark);
      c.restore();
      return;
    }
    if (fade) {
      drawPage(flat, base, currentBookmark);
      if (target != null) {
        draw(target, p);
      } else {
        // Fast Fade is an explicit mode; Curl never blends two texts.
        c.saveLayer(
          Offset.zero & s,
          Paint()..color = Color.fromRGBO(255, 255, 255, p),
        );
        drawPage(flatOther, target, otherBookmark);
        c.restore();
      }
      return;
    }
    if (shader == null ||
        base == null ||
        target == null ||
        (paperInsets != EdgeInsets.zero &&
            (base.height != sheetPixels || target.height != sheetPixels))) {
      // On renderer failure or memory pressure show just one complete page.
      drawPage(flat, base, currentBookmark);
      return;
    }
    shader!
      ..setFloat(0, s.width)
      ..setFloat(1, s.height)
      ..setFloat(2, prev ? 1 - p : p)
      ..setFloat(3, tilt)
      ..setFloat(4, paper.r)
      ..setFloat(5, paper.g)
      ..setFloat(6, paper.b)
      ..setFloat(7, base.width.toDouble())
      ..setFloat(8, base.height.toDouble())
      ..setFloat(9, body.top)
      ..setFloat(10, body.height)
      ..setFloat(11, topPixels.toDouble())
      ..setFloat(
        12,
        paperInsets == EdgeInsets.zero
            ? base.height.toDouble()
            : textureBodyHeight.toDouble(),
      )
      ..setImageSampler(0, prev ? target : base)
      ..setImageSampler(1, prev ? base : target);
    c.drawRect(Offset.zero & s, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(Turn old) =>
      old.current != current ||
      old.currentBookmark != currentBookmark ||
      old.otherBookmark != otherBookmark ||
      old.bookmarkTop != bookmarkTop ||
      old.bookmarkMargin != bookmarkMargin ||
      old.bookmarkPreview != bookmarkPreview ||
      old.paperInsets != paperInsets ||
      old.paper != paper ||
      old.rasterScaleX != rasterScaleX ||
      old.rasterScaleY != rasterScaleY ||
      old.waiting != waiting ||
      old.flat != flat ||
      old.flatOther != flatOther ||
      old.p != p ||
      (p > 0 &&
          (old.other != other ||
              old.tilt != tilt ||
              old.prev != prev ||
              old.scroll != scroll ||
              old.fade != fade ||
              old.shader != shader));
}

({double width, double height, double baseline}) _measureReaderText(
  BuildContext context,
  String text,
  TextStyle style, {
  TextScaler textScaler = TextScaler.noScaling,
}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    maxLines: 1,
    textScaler: textScaler,
  )..layout();
  final measured = (
    width: painter.width,
    height: painter.height,
    baseline: painter.computeDistanceToActualBaseline(TextBaseline.alphabetic),
  );
  painter.dispose();
  return measured;
}

class _ReaderReturnText extends StatelessWidget {
  const _ReaderReturnText({
    required this.label,
    required this.semanticLabel,
    required this.ink,
    required this.onPressed,
    this.height = 44,
    this.topPadding = 0,
    this.boxWidth,
    this.textHeight,
  });
  final String label;
  final String semanticLabel;
  final Color ink;
  final VoidCallback? onPressed;
  final double height;
  final double topPadding;
  final double? boxWidth;
  final double? textHeight;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      label,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.visible,
      style: TextStyle(
        fontFamily: appFontFamily(settings),
        fontFamilyFallback: appFontFallback(settings),
        fontSize: 12,
        fontWeight: FontWeight.w400,
        color: ink,
      ),
    );
    final content = boxWidth == null
        ? text
        : SizedBox(
            width: boxWidth,
            height: textHeight,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.topRight,
              child: text,
            ),
          );
    final button = SizedBox(
      height: height,
      child: CupertinoButton(
        key: const ValueKey('reader-return-to-source'),
        padding: EdgeInsets.zero,
        minimumSize: const Size(44, 44),
        alignment: Alignment.topRight,
        pressedOpacity: LeafMotion.pressOpacity,
        onPressed: onPressed,
        child: Padding(
          padding: EdgeInsets.only(top: topPadding),
          child: content,
        ),
      ),
    );
    return Semantics(
      button: true,
      label: semanticLabel,
      onTap: onPressed,
      excludeSemantics: true,
      child: button,
    );
  }
}

