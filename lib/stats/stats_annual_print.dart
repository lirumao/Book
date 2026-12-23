part of '../main.dart';

/// Single finite print sheet. It is intentionally NOT a capture of the
/// virtualized screen: nothing below the viewport may disappear from the PNG.
class _AnnualStatsPrint extends StatefulWidget {
  final _StatsView view;
  final GlobalKey reportKey;
  const _AnnualStatsPrint({required this.view, required this.reportKey});
  @override
  State<_AnnualStatsPrint> createState() => _AnnualStatsPrintState();
}

class _AnnualStatsPrintState extends State<_AnnualStatsPrint> {
  bool _saving = false;
  // Wait for the exact ImageProviders selected by cover(), including its
  // original → custom → generated fallback chain, at their real decode size.
  Future<void> _readyCovers() async {
    final required = widget.view.part.ranking.take(16).length;
    if (required == 0) return;
    for (var pass = 0; pass < 4; pass++) {
      if (!mounted) throw StateError('preview closed');
      final entry = widget.reportKey.currentContext;
      if (entry is! Element) throw StateError('print surface absent');
      int ready = 0;
      final jobs = <Future<void>>[];
      void walk(Element e) {
        final w = e.widget;
        if (w is RawImage && w.image != null) ready++;
        if (w is Image)
          jobs.add(precacheImage(w.image, e, onError: (_, __) {}));
        e.visitChildren(walk);
      }

      entry.visitChildren(walk);
      if (ready >= required) return;
      if (jobs.isNotEmpty) await Future.wait(jobs);
      await WidgetsBinding.instance.endOfFrame;
    }
    throw StateError('cover could not be decoded');
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    ui.Image? output;
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      await _readyCovers().timeout(const Duration(seconds: 8));
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final box = widget.reportKey.currentContext?.findRenderObject();
      if (box is! RenderRepaintBoundary || !box.hasSize || box.size.isEmpty) {
        throw StateError('empty archive');
      }
      final ratio = min(2.0, 4096 / max(box.size.width, box.size.height));
      output = await box.toImage(pixelRatio: ratio);
      final encoded = await output.toByteData(format: ui.ImageByteFormat.png);
      if (encoded == null) throw StateError('empty png');
      final saved = await bridge.invokeMethod<Object?>('save', {
        'bytes': encoded.buffer.asUint8List(
          encoded.offsetInBytes,
          encoded.lengthInBytes,
        ),
        'name': '${widget.view.anchor.year} 年阅读档案.png',
        'type': 'image/png',
      });
      // Native save returns true on success; cancellation is intentionally silent.
      if (mounted && saved == true) await message(context, '年度阅读档案已保存');
    } catch (_) {
      if (mounted) await message(context, '无法导出图片');
    } finally {
      output?.dispose();
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final v = widget.view, r = v.part, y = v.anchor.year;
    final peak = v.bars.fold<int>(0, max), i = v.bars.indexOf(peak);
    final ink = CupertinoColors.label.resolveFrom(c), blue = _statsCobalt(c);
    Widget line(
      String text, {
      double size = 15,
      FontWeight weight = FontWeight.w400,
    }) => Text(
      text,
      style: TextStyle(
        fontSize: size,
        fontWeight: weight,
        color: ink,
        height: 1.4,
        fontFeatures: LeafTypography.numbers,
      ),
    );
    return CupertinoPageScaffold(
      navigationBar: const CupertinoNavigationBar(
        transitionBetweenRoutes: false,
        middle: Text('年度阅读档案'),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: RepaintBoundary(
                  key: widget.reportKey,
                  child: ColoredBox(
                    key: const ValueKey('stats-export-surface'),
                    color: LeafColors.appSurface.resolveFrom(c),
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          line(
                            v.scope.id == null
                                ? '$bookAppName · $y 年阅读档案'
                                : '${books[v.scope.id]?['title'] ?? bookAppName} · $y 年阅读档案',
                            size: 20,
                            weight: FontWeight.w600,
                          ),
                          const SizedBox(height: 16),
                          line(_readingDetail(r.ms), size: 28),
                          line(
                            '阅读 ${r.days.length} 天 · ${r.volumes.length} 本 · 读完 ${r.finished} 本',
                          ),
                          line(
                            '阅读日日均 ${_statsDuration(r.days.isEmpty ? 0 : r.ms ~/ r.days.length)} · ${r.annotations} 条高亮与批注',
                          ),
                          const SizedBox(height: 24),
                          line('每月阅读', size: 20, weight: FontWeight.w600),
                          for (int m = 0; m < 12; m++)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  line(
                                    '${m + 1} 月　${_readingDetail(v.bars[m])}',
                                    size: 14,
                                  ),
                                  if (peak > 0 && v.bars[m] > 0)
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: FractionallySizedBox(
                                        widthFactor: v.bars[m] / peak,
                                        child: ColoredBox(
                                          color: blue,
                                          child: const SizedBox(height: 2),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          const SizedBox(height: 16),
                          line('阅读日历', size: 20, weight: FontWeight.w600),
                          line('每月从周一开始 · 颜色按当日阅读时长分级', size: 12),
                          _StatsPrintCalendar(y, r.days),
                          line(
                            '本年最长连续阅读　${calendarStreaks(r.days.keys, dateKey(DateTime(y, 12, 31))).longest} 天',
                            size: 14,
                          ),
                          if (peak > 0) line('最活跃月份　${i + 1} 月'),
                          if (r.ranking.isNotEmpty) ...[
                            const SizedBox(height: 24),
                            line(
                              '阅读最久　${books[r.ranking.first]?['title'] ?? ''}',
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final k in r.ranking.take(16))
                                  SizedBox(
                                    width: 50,
                                    child: cover(k, hero: false),
                                  ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            CupertinoButton(
              key: const ValueKey('stats-annual-save'),
              onPressed: _saving ? null : _save,
              child: Text(_saving ? '正在保存' : '保存图片'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Print-only annual calendar: all twelve bounded month grids paint on the single export surface.
class _StatsPrintCalendar extends StatelessWidget {
  const _StatsPrintCalendar(this.year, this.days);
  final int year;
  final Map<String, int> days;
  @override
  Widget build(BuildContext c) {
    final palette = CupertinoTheme.brightnessOf(c) == Brightness.dark
        ? _statsHeatDark
        : _statsHeatLight;
    final muted = LeafColors.muted.resolveFrom(c);
    return LayoutBuilder(
      key: const ValueKey('stats-print-calendar'),
      builder: (context, box) {
        final columns =
            box.maxWidth < 280 || MediaQuery.textScalerOf(c).scale(12) > 17
            ? 2
            : 3;
        final width = (box.maxWidth - 8 * (columns - 1)) / columns;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (int m = 1; m <= 12; m++)
              SizedBox(
                width: width,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$m 月', style: _statsCaption(c, size: 12)),
                    for (int w = 0; w < 6; w++)
                      Row(
                        children: [
                          for (int k = 0; k < 7; k++)
                            Expanded(
                              child: Builder(
                                builder: (_) {
                                  final n =
                                      w * 7 +
                                      k -
                                      (DateTime(year, m).weekday - 1) +
                                      1;
                                  final inside =
                                      n > 0 &&
                                      n <= DateTime(year, m + 1, 0).day;
                                  final v = inside
                                      ? (days[dateKey(DateTime(year, m, n))] ??
                                            0)
                                      : 0;
                                  return Container(
                                    height: 7,
                                    margin: const EdgeInsets.all(.65),
                                    color: inside
                                        ? (v > 0
                                              ? palette[_statsHeatLevel(v)]
                                              : muted.withValues(alpha: .13))
                                        : null,
                                  );
                                },
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
