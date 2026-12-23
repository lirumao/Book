part of 'main.dart';

final class _PdfSelection {
  _PdfSelection(this.page, this.text, this.boxes);
  final int page;
  final String text;
  final List<Rect> boxes;
}

/// Keep the PDF's page-local points separate from EPUB UTF-16 annotation offsets.
extension _PdfTextSelectionUI on _Reader {
  void _startPdfSelection(Layout l, int target, Offset hit) {
    if (hit.dy < 36 || hit.dy > l.size.height - 38) return;
    _pdfStart = (target, hit);
    _pdfEnd = null;
    unawaited(_requestPdfSelection(l, target, hit));
  }

  void _movePdfSelection(Offset finger) {
    final start = _pdfStart, l = layout;
    final local = _selectionViewportPoint(finger);
    if (start == null || l == null || local == null) return;
    final (target, mapped) = _scrollHit(l, local);
    if (target == start.$1 && (mapped - start.$2).distance >= 5) {
      _pdfEnd = mapped;
    }
  }

  void _endPdfSelection() {
    final start = _pdfStart, end = _pdfEnd, l = layout;
    _pdfStart = null;
    _pdfEnd = null;
    if (start != null && end != null && l != null && idle) {
      unawaited(_requestPdfSelection(l, start.$1, start.$2, end: end));
    }
  }

  Future<void> _requestPdfSelection(
    Layout l,
    int target,
    Offset hit, {
    Offset? end,
  }) async {
    final body = l.size.height - 74;
    if (body <= 0 || l.size.width <= 0) return;
    final ticket = ++_pdfSelectionTicket, version = epoch;
    try {
      final result = await bridge
          .invokeMapMethod<String, dynamic>('pdfSelectText', {
            'id': widget.id,
            'page': target,
            'x': (hit.dx / l.size.width).clamp(0.0, 1.0),
            'y': ((hit.dy - 36) / body).clamp(0.0, 1.0),
            'aspect': l.size.width / body,
            if (end != null) 'endX': (end.dx / l.size.width).clamp(0.0, 1.0),
            if (end != null) 'endY': ((end.dy - 36) / body).clamp(0.0, 1.0),
          });
      if (!mounted ||
          !idle ||
          version != epoch ||
          ticket != _pdfSelectionTicket ||
          layout != l ||
          result == null)
        return;
      final text = result['text'], coordinates = result['boxes'];
      if (text is! String ||
          text.isEmpty ||
          text.length > 64000 ||
          coordinates is! List ||
          coordinates.length > 512)
        return;
      final boxes = <Rect>[];
      for (final box in coordinates) {
        if (box is! List ||
            box.length != 4 ||
            box.any((v) => v is! num || !v.isFinite || v < 0 || v > 1))
          continue;
        final r = Rect.fromLTRB(
          (box[0] as num).toDouble(),
          (box[1] as num).toDouble(),
          (box[2] as num).toDouble(),
          (box[3] as num).toDouble(),
        );
        if (!r.isEmpty) boxes.add(r);
      }
      if (boxes.isEmpty) return;
      // ignore: invalid_use_of_protected_member
      setState(() {
        _pdfSelection = _PdfSelection(target, text, boxes);
        tools = false;
      });
    } on MissingPluginException {
      // Older Android versions and image-only PDFs remain readable.
    } on PlatformException {
      // An unavailable selection does not interrupt browsing the page.
    }
  }

  Widget _pdfSelectionOverlay(Layout l, Color paper) {
    final selection = _pdfSelection!;
    final viewport = Offset.zero & l.size;
    Widget overlay(BuildContext context) {
      if (!_scrollMode && selection.page != page)
        return const SizedBox.shrink();
      final top = _scrollScreenTop(l, selection.page) + 36;
      final height = l.size.height - 74;
      final boxes = <Rect>[
        for (final r in selection.boxes)
          Rect.fromLTRB(
            r.left * l.size.width,
            top + r.top * height,
            r.right * l.size.width,
            top + r.bottom * height,
          ).intersect(viewport),
      ].where((r) => !r.isEmpty).toList();
      if (boxes.isEmpty) return const SizedBox.shrink();
      final target = boxes.first;
      final y = target.top >= 52
          ? target.top - 48
          : min(l.size.height - 48, target.bottom + 5);
      final dark = paper.computeLuminance() < .3;
      return Stack(
        children: [
          for (final r in boxes)
            Positioned.fromRect(
              rect: r,
              child: IgnorePointer(
                child: ColoredBox(
                  color: (dark ? bookDarkAccent : accent).withValues(
                    alpha: .32,
                  ),
                ),
              ),
            ),
          Positioned(
            left: (target.center.dx - 45).clamp(
              4.0,
              max(4.0, l.size.width - 94),
            ),
            top: max(0, y),
            child: CupertinoButton(
              color: dark ? bookDarkSheet : CupertinoColors.white,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              minimumSize: const Size(84, 44),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: selection.text));
                if (mounted && identical(_pdfSelection, selection))
                  // ignore: invalid_use_of_protected_member
                  setState(clear);
              },
              child: Text(
                '复制',
                style: TextStyle(
                  color: dark ? bookDarkText : CupertinoColors.black,
                  fontSize: 14,
                ),
              ),
            ),
          ),
        ],
      );
    }

    final controller = _continuous;
    return Positioned.fill(
      child: controller == null
          ? Builder(builder: overlay)
          : AnimatedBuilder(
              animation: controller,
              builder: (c, _) => overlay(c),
            ),
    );
  }
}
