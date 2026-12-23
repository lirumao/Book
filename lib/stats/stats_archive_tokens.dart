part of '../main.dart';

// Reading archive (single book): one pure-white editorial page shared by day,
// week, month, year and all-time. The time matrices, mini calendars and the
// percentile progress matrix all paint from immutable vector snapshots; the
// surrounding stats overview and history routes keep their own projections.

abstract final class _ArchiveTokens {
  static const double gutter = 20;

  static const bg = CupertinoDynamicColor.withBrightness(
    color: Color(0xffffffff),
    darkColor: bookDarkSurface,
  );
  static const text = CupertinoDynamicColor.withBrightness(
    color: Color(0xff171717),
    darkColor: bookDarkText,
  );
  static const disabled = CupertinoDynamicColor.withBrightness(
    color: Color(0xffbebebe),
    darkColor: Color(0xff5c5c66),
  );
  static const line = CupertinoDynamicColor.withBrightness(
    color: Color(0xffeeeeee),
    darkColor: Color(0x1fffffff),
  );
  static const track = CupertinoDynamicColor.withBrightness(
    color: Color(0xfff1f1f3),
    darkColor: Color(0xff2a2b31),
  );
}

Color _archiveLine(BuildContext c) {
  if (MediaQuery.highContrastOf(c)) {
    return _ArchiveTokens.text.resolveFrom(c).withValues(alpha: .28);
  }
  return _ArchiveTokens.line.resolveFrom(c);
}

// Archive-only semantic palette. The light values follow the confirmed design;
// dark mode keeps the same ordering and hierarchy without inverting luminance.
const _archiveAccent = CupertinoDynamicColor.withBrightness(
  color: Color(0xFF345C9D),
  darkColor: Color(0xFF8FB2EC),
);
const _archivePrimaryText = CupertinoDynamicColor.withBrightness(
  color: Color(0xFF111111),
  darkColor: bookDarkText,
);
const _archiveSecondaryText = CupertinoDynamicColor.withBrightness(
  color: Color(0xFF858C96),
  darkColor: Color(0xFF9DA0A9),
);
const _archiveDateText = CupertinoDynamicColor.withBrightness(
  color: Color(0xFF626975),
  darkColor: Color(0xFFC4C7CF),
);
const _archiveInactiveCell = CupertinoDynamicColor.withBrightness(
  color: Color(0xFFF3F4F6),
  darkColor: Color(0xFF24252A),
);
const _archiveFutureCell = CupertinoDynamicColor.withBrightness(
  color: Color(0xFFFAFAFB),
  darkColor: Color(0xFF1C1D21),
);
const _archiveFutureText = CupertinoDynamicColor.withBrightness(
  color: Color(0xFFC9CDD4),
  darkColor: Color(0xFF54565F),
);
const _archiveMicroCell = CupertinoDynamicColor.withBrightness(
  color: Color(0xFFECEEF2),
  darkColor: Color(0xFF2B2D33),
);
const _archiveReadingLight = CupertinoDynamicColor.withBrightness(
  color: Color(0xFFEAF0F9),
  darkColor: Color(0xFF1F2836),
);
const _archiveReadingMedium = CupertinoDynamicColor.withBrightness(
  color: Color(0xFFDFE9F8),
  darkColor: Color(0xFF263549),
);
const _archiveReadingStrong = CupertinoDynamicColor.withBrightness(
  color: Color(0xFFCBDCF1),
  darkColor: Color(0xFF304766),
);
const _archiveReadingDeep = CupertinoDynamicColor.withBrightness(
  color: Color(0xFFAEC5E7),
  darkColor: Color(0xFF3E5C86),
);
const _archiveProgressInactive = CupertinoDynamicColor.withBrightness(
  color: Color(0xFFE7E9ED),
  darkColor: Color(0xFF2A2C32),
);
const _archiveAllCell = CupertinoDynamicColor.withBrightness(
  color: Color(0xFFF0F2F5),
  darkColor: Color(0xFF24252A),
);
const _archiveAllLabelInactive = CupertinoDynamicColor.withBrightness(
  color: Color(0xFF969DA7),
  darkColor: Color(0xFF7E828C),
);
const _archiveWeekdayLabel = CupertinoDynamicColor.withBrightness(
  color: Color(0xFF9398A0),
  darkColor: Color(0xFF7E828C),
);

Color _archiveAccentOf(BuildContext c) => _archiveAccent.resolveFrom(c);

// Central duration thresholds for reading-cell colour. Stable ordering: a
// longer reading day never falls back to a lighter step.
int _archiveReadingLevel(int durationMs) {
  if (durationMs <= 0) return 0;
  if (durationMs < 60 * 1000) return 1;
  if (durationMs < 15 * 60 * 1000) return 2;
  if (durationMs < 30 * 60 * 1000) return 3;
  return 4;
}

Color _archiveReadingCellColor(BuildContext c, int durationMs) {
  return switch (_archiveReadingLevel(durationMs)) {
    1 => _archiveReadingLight.resolveFrom(c),
    2 => _archiveReadingMedium.resolveFrom(c),
    3 => _archiveReadingStrong.resolveFrom(c),
    4 => _archiveReadingDeep.resolveFrom(c),
    _ => _archiveInactiveCell.resolveFrom(c),
  };
}

// Matches the archive duration contract: hours drop seconds, minutes keep a
// lossless two-digit seconds remainder, single seconds stand alone.
List<(String, String)> _archiveDurationUnits(int durationMs) {
  final seconds = (max(0, durationMs) / 1000).round();
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  final remainder = seconds % 60;
  if (hours > 0) return [('$hours', '小时'), ('$minutes', '分')];
  if (minutes > 0) {
    return [('$minutes', '分'), (remainder.toString().padLeft(2, '0'), '秒')];
  }
  return [('$remainder', '秒')];
}

String _archiveDurationCompact(int durationMs) =>
    _archiveDurationUnits(durationMs).map((u) => '${u.$1}${u.$2}').join();

String _archiveWeekdayLabelOf(DateTime d) => '星期${'一二三四五六日'[d.weekday - 1]}';

DateTime _archiveWeekStart(DateTime d) => _civilAdd(d, 1 - d.weekday);

String _archiveDotDate(DateTime d) =>
    '${d.year}.${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}';

String _archiveWeekLabel(DateTime anchor, DateTime today) {
  final a = _archiveWeekStart(anchor);
  final b = _civilAdd(a, 6);
  final withYear = a.year != today.year || b.year != a.year;
  if (withYear && a.year != b.year) {
    return '${a.year}年${a.month}月${a.day}日—${b.year}年${b.month}月${b.day}日';
  }
  final head = withYear
      ? '${a.year}年${a.month}月${a.day}日'
      : '${a.month}月${a.day}日';
  final tail = a.month == b.month ? '${b.day}日' : '${b.month}月${b.day}日';
  return '$head—$tail';
}

String _archiveDayLabel(DateTime d, DateTime today) {
  final year = d.year == today.year ? '' : '${d.year}年';
  return '$year${d.month}月${d.day}日';
}

(int, int) _archiveMonthSummary(Map<String, int> days, int year, int month) {
  var active = 0, ms = 0;
  final last = DateTime(year, month + 1, 0).day;
  for (var d = 1; d <= last; d++) {
    final v = days[dateKey(DateTime(year, month, d))] ?? 0;
    if (v > 0) {
      active++;
      ms += v;
    }
  }
  return (active, ms);
}

int _archiveActiveDaysInRange(
  Map<String, int> days,
  DateTime from,
  DateTime to,
) {
  var count = 0;
  for (var d = from; !d.isAfter(to); d = _civilAdd(d, 1)) {
    if ((days[dateKey(d)] ?? 0) > 0) count++;
  }
  return count;
}

int _archiveActiveDaysInYear(List<String> dates, int year) {
  final prefix = '${year.toString().padLeft(4, '0')}-';
  var count = 0;
  for (final d in dates) {
    if (d.startsWith(prefix)) count++;
  }
  return count;
}

DateTime _archivePreferredDayForMonth(
  int year,
  int month,
  Map<String, int> days,
  DateTime today,
) {
  if (year == today.year && month == today.month) return today;
  final last = DateTime(year, month + 1, 0).day;
  for (var day = last; day >= 1; day--) {
    final d = DateTime(year, month, day);
    if ((days[dateKey(d)] ?? 0) > 0) return d;
  }
  return DateTime(year, month, 1);
}

typedef _ArchivePercent = ({int value, bool hasValue, double fraction});

_ArchivePercent _archivePercent(int? position, int length) {
  if (position == null || length <= 0) {
    return (value: 0, hasValue: false, fraction: 0);
  }
  final clamped = position.clamp(0, length);
  final fraction = clamped / length;
  var value = (100 * fraction).round();
  // Valid sub-1% progress must never read as zero.
  if (fraction > 0 && value == 0) value = 1;
  return (value: value, hasValue: true, fraction: fraction);
}

class _ArchiveDivider extends StatelessWidget {
  const _ArchiveDivider();
  @override
  Widget build(BuildContext c) => SizedBox(
    height: .8,
    width: double.infinity,
    child: ColoredBox(color: _archiveLine(c)),
  );
}

// ---------------------------------------------------------------------------
// Shared vector tiles (day, week, month and all-time month index)
// ---------------------------------------------------------------------------

class _ArchiveTile {
  const _ArchiveTile({
    required this.rect,
    required this.hitRect,
    required this.label,
    required this.background,
    required this.foreground,
    required this.radius,
    required this.fontSize,
    required this.fontWeight,
    this.markRect,
    this.markColor,
    this.markRadius = 0,
  });
  final Rect rect, hitRect;
  final String? label;
  final Color background, foreground;
  final double radius, fontSize;
  final FontWeight fontWeight;
  final Rect? markRect;
  final Color? markColor;
  final double markRadius;

  @override
  bool operator ==(Object other) =>
      other is _ArchiveTile &&
      other.rect == rect &&
      other.hitRect == hitRect &&
      other.label == label &&
      other.background == background &&
      other.foreground == foreground &&
      other.radius == radius &&
      other.fontSize == fontSize &&
      other.fontWeight == fontWeight &&
      other.markRect == markRect &&
      other.markColor == markColor &&
      other.markRadius == markRadius;

  @override
  int get hashCode => Object.hash(
    rect,
    hitRect,
    label,
    background,
    foreground,
    radius,
    fontSize,
    fontWeight,
    markRect,
    markColor,
    markRadius,
  );
}

class _ArchiveVectorLabel {
  const _ArchiveVectorLabel({
    required this.label,
    required this.position,
    required this.fontSize,
    required this.color,
  });
  final String label;
  final Offset position;
  final double fontSize;
  final Color color;

  @override
  bool operator ==(Object other) =>
      other is _ArchiveVectorLabel &&
      other.label == label &&
      other.position == position &&
      other.fontSize == fontSize &&
      other.color == color;

  @override
  int get hashCode => Object.hash(label, position, fontSize, color);
}

class _ArchiveTimePainter extends CustomPainter {
  _ArchiveTimePainter({
    required this.tiles,
    required this.labels,
    required this.viewportHeight,
    this.fontFamily,
  });

  final List<_ArchiveTile> tiles;
  final List<_ArchiveVectorLabel> labels;
  final double viewportHeight;
  final String? fontFamily;

  void _drawCenteredText(
    Canvas canvas,
    String label,
    Offset center,
    double fontSize,
    Color color,
    FontWeight weight,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: color,
          fontFamily: fontFamily,
          fontSize: fontSize,
          fontWeight: weight,
          height: 1.0,
          fontFeatures: LeafTypography.numbers,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    painter.paint(
      canvas,
      Offset(center.dx - painter.width / 2, center.dy - painter.height / 2),
    );
    painter.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final scale = min(size.width / 320.0, size.height / viewportHeight);
    canvas.save();
    canvas.translate(
      (size.width - 320 * scale) / 2,
      (size.height - viewportHeight * scale) / 2,
    );
    canvas.scale(scale);
    final paint = Paint()..isAntiAlias = true;

    for (final label in labels) {
      _drawCenteredText(
        canvas,
        label.label,
        label.position,
        label.fontSize,
        label.color,
        FontWeight.w400,
      );
    }

    for (final tile in tiles) {
      paint.color = tile.background;
      final rrect = RRect.fromRectAndRadius(
        tile.rect,
        Radius.circular(tile.radius),
      );
      canvas.drawRRect(rrect, paint);
      final mark = tile.markRect, markColor = tile.markColor;
      if (mark != null && markColor != null) {
        paint.color = markColor;
        canvas.drawRRect(
          RRect.fromRectAndRadius(mark, Radius.circular(tile.markRadius)),
          paint,
        );
      }
      final text = tile.label;
      if (text != null && text.isNotEmpty) {
        _drawCenteredText(
          canvas,
          text,
          tile.rect.center,
          tile.fontSize,
          tile.foreground,
          tile.fontWeight,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ArchiveTimePainter oldDelegate) =>
      !listEquals(oldDelegate.tiles, tiles) ||
      !listEquals(oldDelegate.labels, labels) ||
      oldDelegate.viewportHeight != viewportHeight ||
      oldDelegate.fontFamily != fontFamily;
}

class _ArchiveHitTarget {
  const _ArchiveHitTarget({
    required this.id,
    required this.label,
    required this.enabled,
    required this.selected,
    this.onTap,
  });
  final String id, label;
  final bool enabled, selected;
  final VoidCallback? onTap;
}

/// Paints one 320-unit-wide vector matrix and lays non-overlapping semantic
/// hit regions over the same rects. Text scaling zooms the whole vector matrix
/// (horizontal scroll when needed) so labels stay legible without clipping.
class _ArchiveTimeMatrix extends StatelessWidget {
  const _ArchiveTimeMatrix({
    required this.tiles,
    required this.labels,
    required this.viewportHeight,
    required this.targets,
    required this.keyPrefix,
    this.paintKey,
  });

  final List<_ArchiveTile> tiles;
  final List<_ArchiveVectorLabel> labels;
  final double viewportHeight;
  final List<_ArchiveHitTarget> targets;
  final String keyPrefix;
  final Key? paintKey;

  @override
  Widget build(BuildContext c) {
    final scaler = MediaQuery.textScalerOf(c);
    final zoom = max(1.0, scaler.scale(13) / 13);
    final fontFamily = DefaultTextStyle.of(c).style.fontFamily;
    return LayoutBuilder(
      builder: (c, box) {
        final available = max(1.0, box.maxWidth);
        final width = available * zoom;
        final height = width * viewportHeight / 320.0;
        final scale = min(width / 320.0, height / viewportHeight);
        final ox = (width - 320 * scale) / 2;
        final oy = (height - viewportHeight * scale) / 2;
        final matrix = SizedBox(
          width: width,
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ExcludeSemantics(
                child: RepaintBoundary(
                  child: CustomPaint(
                    key: paintKey,
                    painter: _ArchiveTimePainter(
                      tiles: tiles,
                      labels: labels,
                      viewportHeight: viewportHeight,
                      fontFamily: fontFamily,
                    ),
                  ),
                ),
              ),
              for (var i = 0; i < tiles.length && i < targets.length; i++)
                Builder(
                  builder: (_) {
                    final t = targets[i], rect = tiles[i].hitRect;
                    return Positioned(
                      left: ox + rect.left * scale,
                      top: oy + rect.top * scale,
                      width: rect.width * scale,
                      height: rect.height * scale,
                      child: Semantics(
                        key: ValueKey('$keyPrefix-${t.id}'),
                        container: true,
                        button: t.enabled,
                        enabled: t.enabled,
                        selected: t.selected,
                        label: t.label,
                        onTap: t.enabled ? t.onTap : null,
                        child: ExcludeSemantics(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            excludeFromSemantics: true,
                            onTap: t.enabled ? t.onTap : null,
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
        );
        if (zoom <= 1.001) return matrix;
        return SingleChildScrollView(
          primary: false,
          scrollDirection: Axis.horizontal,
          child: matrix,
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Year mini calendars
// ---------------------------------------------------------------------------

class _ArchiveMiniMonthPainter extends CustomPainter {
  _ArchiveMiniMonthPainter({
    required this.year,
    required this.month,
    required this.inactiveColor,
    required this.accentColor,
    required this.activeDays,
  });

  final int year, month;
  final Color inactiveColor, accentColor;
  final Set<String> activeDays;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final scale = min(size.width / 65.0, size.height / 51.0);
    canvas.save();
    canvas.translate(
      (size.width - 65 * scale) / 2,
      (size.height - 51 * scale) / 2,
    );
    canvas.scale(scale);

    final firstDay = DateTime(year, month, 1);
    final leading = firstDay.weekday - 1;
    final days = DateTime(year, month + 1, 0).day;
    final paint = Paint()..isAntiAlias = true;
    for (var day = 1; day <= days; day++) {
      final index = leading + day - 1;
      final column = index % 7;
      final row = index ~/ 7;
      final key = dateKey(DateTime(year, month, day));
      paint.color = activeDays.contains(key) ? accentColor : inactiveColor;
      final rect = Rect.fromLTWH(3 + column * 8.5, 3 + row * 8.0, 6.2, 6.2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(1.35)),
        paint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ArchiveMiniMonthPainter oldDelegate) =>
      oldDelegate.year != year ||
      oldDelegate.month != month ||
      oldDelegate.inactiveColor != inactiveColor ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.activeDays != activeDays;
}

// ---------------------------------------------------------------------------
// Percentile progress matrix (100 micro cells = 1% each)
// ---------------------------------------------------------------------------

class _ArchiveProgressMatrixPainter extends CustomPainter {
  _ArchiveProgressMatrixPainter({
    required this.progress,
    required this.activeColor,
    required this.inactiveColor,
  });

  final double progress;
  final Color activeColor, inactiveColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final scale = min(size.width / 148.0, size.height / 65.0);
    final normalized = progress.isFinite
        ? progress.clamp(0.0, 1.0).toDouble()
        : 0.0;
    final cellProgress = normalized * 100;
    canvas.save();
    canvas.translate(
      (size.width - 148 * scale) / 2,
      (size.height - 65 * scale) / 2,
    );
    canvas.scale(scale);
    final paint = Paint()..isAntiAlias = true;

    for (var i = 0; i < 100; i++) {
      final column = i % 20;
      final row = i ~/ 20;
      final rect = Rect.fromLTWH(column * 7.4, row * 12.0, 5.2, 9.5);
      final rounded = RRect.fromRectAndRadius(rect, const Radius.circular(1.3));
      paint.color = inactiveColor;
      canvas.drawRRect(rounded, paint);

      final fraction = (cellProgress - i).clamp(0.0, 1.0).toDouble();
      if (fraction <= 0) continue;
      paint.color = activeColor;
      if (fraction >= 1.0) {
        canvas.drawRRect(rounded, paint);
      } else {
        canvas.save();
        canvas.clipRRect(rounded);
        canvas.drawRect(
          Rect.fromLTWH(
            rect.left,
            rect.top,
            rect.width * fraction,
            rect.height,
          ),
          paint,
        );
        canvas.restore();
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ArchiveProgressMatrixPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.inactiveColor != inactiveColor;
}

// ---------------------------------------------------------------------------
// Page pieces
