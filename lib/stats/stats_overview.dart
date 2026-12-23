part of '../main.dart';

extension _StatsOverview on _Stats {

  DateTime _earliest(ReadingScope? s, DateTime now) {
    // Finishes and annotations can predate the first recorded timed page.
    final candidate = s?.earliestKey;
    final first = candidate == null ? null : DateTime.tryParse(candidate);
    return first != null && first.isBefore(now) ? first : now;
  }

  int _overviewActiveDays(_StatsView v) =>
      v.part.days.values.where((ms) => ms > 0).length;

  bool _overviewSelectable(_StatsView v, int i) {
    if (i < 0 || i >= v.bars.length) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (v.period == 0) {
      final day = _statsDateOnly(v.anchor);
      return day.isBefore(today) || (day == today && i <= now.hour);
    }
    if (v.period == 1 || v.period == 2) {
      return !_civilAdd(v.firstBar, i).isAfter(today);
    }
    if (v.period == 3 && v.anchor.year == today.year) {
      return i <= now.month - 1;
    }
    return true;
  }

  String _overviewStatus(_StatsView v, int? selected) {
    if (selected == null) {
      if (v.period == 0) return '按小时';
      return '${_overviewActiveDays(v)} 天有阅读';
    }
    final ms = v.bars[selected];
    final value = ms > 0 ? _readingDetail(ms) : '无时长记录';
    if (v.period == 0) {
      final start = selected.toString().padLeft(2, '0');
      final end = (selected + 1).toString().padLeft(2, '0');
      return '$start:00–$end:00 · $value';
    }
    if (v.period == 3) return '${selected + 1}月 · $value';
    if (v.period == 4) {
      if (v.byYear) return '${v.firstBar.year + selected}年 · $value';
      final d = DateTime(v.firstBar.year, v.firstBar.month + selected);
      return '${d.year}年${d.month}月 · $value';
    }
    final d = _civilAdd(v.firstBar, selected);
    final name = v.period == 1 ? '周${'一二三四五六日'[d.weekday - 1]}' : '${d.day}日';
    return '$name · $value';
  }

  Future<void> _openDayRecord(_StatsView v, int i) async {
    final date = dateKey(_civilAdd(v.firstBar, i));
    await _showStatsDay(
      context,
      projection: _projection,
      id: null,
      date: date,
      changed: _refresh,
    );
  }

  void _openHistory() {
    _showStatsHistory(
      context,
      projection: _projection,
      id: null,
      changed: _refresh,
    );
  }

  Widget _overviewHeader(BuildContext c) {
    final brand = LeafColors.brand.resolveFrom(c);
    return Row(
      children: [
        Expanded(
          child: Text(
            '统计',
            key: const ValueKey('stats-title'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: LeafTypography.heading.copyWith(
              color: LeafColors.foreground.resolveFrom(c),
            ),
          ),
        ),
        const SizedBox(width: LeafSpacing.sm),
        CupertinoButton(
          key: const ValueKey('stats-history-entry'),
          minimumSize: const Size.square(LeafSpacing.target),
          padding: EdgeInsets.zero,
          pressedOpacity: LeafMotion.pressOpacity,
          onPressed: _openHistory,
          child: LeafCalendarDaysIcon(
            size: 22.5,
            color: brand,
            semanticLabel: '阅读历史',
          ),
        ),
      ],
    );
  }

  Widget _overviewPeriodTab(int i, String label, Color cobalt, Color muted) {
    final active = period == i;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final base = DefaultTextStyle.of(context).style;
    return Semantics(
      button: true,
      selected: active,
      label: label,
      child: ExcludeSemantics(
        child: CupertinoButton(
          key: ValueKey('stats-period-$i'),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          minimumSize: const Size(44, 44),
          pressedOpacity: LeafMotion.pressOpacity,
          onPressed: () {
            if (active) return;
            if (!reduce) leafHaptics.play(LeafHapticIntent.optionToggle);
            _go(i, _last[i] ?? at);
          },
          child: AnimatedDefaultTextStyle(
            duration: reduce ? Duration.zero : const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            style: base.merge(
              TextStyle(
                fontSize: 14,
                height: 1.2,
                fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                color: active ? cobalt : muted,
                fontFeatures: LeafTypography.numbers,
              ),
            ),
            child: Text(label, maxLines: 1, softWrap: false),
          ),
        ),
      ),
    );
  }

  Widget _overviewPeriodRow(BuildContext c) {
    final cobalt = _statsCobalt(c), muted = LeafColors.muted.resolveFrom(c);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 2,
      children: [
        SizedBox(
          height: 44,
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: 1,
            child: Text(
              '阅读时长',
              style: _statsCaption(c, size: 14).copyWith(height: 1.2),
            ),
          ),
        ),
        Wrap(
          key: const ValueKey('stats-periods'),
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final (i, label) in const [
              (0, '每日'),
              (1, '每周'),
              (2, '每月'),
              (3, '每年'),
              (4, '总计'),
            ])
              _overviewPeriodTab(i, label, cobalt, muted),
          ],
        ),
      ],
    );
  }

  Widget _overviewDateRow(BuildContext c, DateTime earliest) {
    final muted = LeafColors.muted.resolveFrom(c);
    final foreground = LeafColors.foreground.resolveFrom(c);
    Widget arrow(int dir, IconData glyph) {
      final enabled = _canShift(dir, earliest);
      return SizedBox(
        width: 44,
        height: 44,
        child: CupertinoButton(
          key: ValueKey(dir < 0 ? 'stats-prev-period' : 'stats-next-period'),
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 44),
          pressedOpacity: LeafMotion.pressOpacity,
          onPressed: enabled ? () => shift(dir, earliest) : null,
          child: Icon(
            glyph,
            size: 19,
            color: enabled
                ? foreground.withValues(alpha: .72)
                : muted.withValues(alpha: .3),
            semanticLabel: dir < 0 ? '上一期' : '下一期',
          ),
        ),
      );
    }

    final dateStyle = TextStyle(
      color: foreground,
      fontSize: 16,
      height: 1.3,
      fontWeight: FontWeight.w600,
      fontFeatures: LeafTypography.numbers,
    );
    final main = _overviewDateLabel(period, at, _today);
    if (period == 4) {
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(
            main,
            key: const ValueKey('stats-date-range'),
            style: dateStyle,
          ),
        ),
      );
    }
    final weekday = period == 0 ? _statsWeekday(at) : null;
    final label = weekday == null ? main : '$main\u3000$weekday';
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: CupertinoButton(
              key: const ValueKey('stats-date-button'),
              padding: const EdgeInsets.symmetric(vertical: 6),
              minimumSize: const Size(44, 44),
              pressedOpacity: LeafMotion.pressOpacity,
              onPressed: () => _pick(
                earliest,
                recordDays: _lastOverview?.scope.days,
              ),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: main),
                    if (weekday != null)
                      TextSpan(
                        text: '\u3000$weekday',
                        style: TextStyle(
                          color: muted,
                          fontSize: 14,
                          height: 1.3,
                          fontWeight: FontWeight.w400,
                          fontFeatures: LeafTypography.numbers,
                        ),
                      ),
                  ],
                ),
                key: const ValueKey('stats-date-range'),
                semanticsLabel: label,
                style: dateStyle,
              ),
            ),
          ),
        ),
        arrow(-1, CupertinoIcons.chevron_left),
        arrow(1, CupertinoIcons.chevron_right),
      ],
    );
  }

  Widget _overviewBookTile(BuildContext c, String id) {
    final exists = _statsBookHasMeta(id);
    final title = _statsBookDisplayTitle(id);
    final author = _statsBookAuthor(id);
    final foreground = LeafColors.foreground.resolveFrom(c);
    final muted = LeafColors.muted.resolveFrom(c);
    final open = exists ? () => _openBook(id) : null;
    return Semantics(
      button: open != null,
      enabled: open != null,
      label:
          '$title${author.isEmpty ? '' : '，$author'}${exists ? '' : '，已移除的书籍'}',
      onTap: open,
      child: ExcludeSemantics(
        child: GestureDetector(
          key: ValueKey('stats-overview-book-$id'),
          behavior: HitTestBehavior.opaque,
          onTap: open,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _statsBookCover(c, id),
              const SizedBox(height: 9),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: exists ? foreground : muted,
                  fontSize: 14,
                  height: 1.35,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (author.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  author,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: muted, fontSize: 12, height: 1.35),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _overviewBooks(BuildContext c, _StatsView v) {
    final ids = v.part.ranking;
    final muted = LeafColors.muted.resolveFrom(c);
    return Column(
      key: const ValueKey('stats-books-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text('读过的书', style: _statsSectionStyle(c)),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              '${ids.length} 本',
              style: _statsCaption(c, size: 14),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (ids.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 6),
            child: Text(
              '这段时间还没有读过的书',
              style: TextStyle(color: muted, fontSize: 14, height: 1.4),
            ),
          )
        else
          LayoutBuilder(
            builder: (c, box) {
              const gap = 16.0;
              final cell = max(0.0, (box.maxWidth - gap * 2) / 3 - .01);
              return Wrap(
                spacing: gap,
                runSpacing: 22,
                children: [
                  for (final id in ids)
                    SizedBox(width: cell, child: _overviewBookTile(c, id)),
                ],
              );
            },
          ),
      ],
    );
  }

  List<Widget> _overviewContent(
    BuildContext c,
    _StatsView v,
    DateTime earliest,
  ) {
    final r = v.part, hasDuration = r.ms > 0;
    return [
      _EditorialSummary(
        key: const ValueKey('editorial-total-slot'),
        elapsed: hasDuration ? r.ms : null,
        overview: true,
      ),
      _overviewDateRow(c, earliest),
      if (hasDuration) ...[
        const SizedBox(height: 4),
        _EditorialHistogram(
          key: const ValueKey('stats-overview-chart'),
          period: v.period,
          start: v.firstBar,
          bars: v.bars,
          allByYear: v.byYear,
          overview: true,
          open: null,
          statusFor: (selected) => _overviewStatus(v, selected),
          canSelect: (i) => _overviewSelectable(v, i),
          onDayRecord: v.period == 1 || v.period == 2
              ? (i) => _openDayRecord(v, i)
              : null,
        ),
        if (v.period == 3) ...[
          const SizedBox(height: 20),
          _YearHeatmap(
            key: const ValueKey('stats-year-heatmap'),
            year: v.anchor.year,
            days: v.part.days,
          ),
        ],
      ],
      const SizedBox(height: 30),
      _OverviewGoals(scope: v.scope, now: _today, onEdit: goal),
      const SizedBox(height: 30),
      _overviewBooks(c, v),
      if (v.period == 3) ...[
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: CupertinoButton(
            key: const ValueKey('stats-export-annual'),
            padding: const EdgeInsets.symmetric(vertical: 8),
            minimumSize: const Size(44, 44),
            pressedOpacity: LeafMotion.pressOpacity,
            onPressed: () => share(v),
            child: Text(
              '导出年度阅读档案',
              style: TextStyle(
                color: _statsCobalt(c),
                fontSize: 15,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
      ],
    ];
  }

  Widget _buildOverview(BuildContext c) {
    final now = _today;
    final reduce = MediaQuery.disableAnimationsOf(c);
    return CupertinoPageScaffold(
      key: const ValueKey('stats-overview-page'),
      backgroundColor: LeafColors.appSurface.resolveFrom(c),
      child: SafeArea(
        bottom: false,
        child: FutureBuilder<_StatsView>(
          future: _load(now),
          builder: (c, snap) {
            final done = snap.connectionState == ConnectionState.done;
            final failed = done && snap.hasError;
            final data = snap.data;
            if (data != null && _matchesPeriod(data)) _lastOverview = data;
            final view = data != null && _matchesPeriod(data)
                ? data
                : _lastOverview;
            final loading = !done && !failed;
            final earliest = _earliest(view?.scope, now);
            return ListView(
              key: const ValueKey('stats-overview-scroll'),
              controller: _statsScroll,
              padding: EdgeInsets.fromLTRB(
                LeafSpacing.gutter,
                LeafSpacing.sm,
                LeafSpacing.gutter,
                124 + MediaQuery.viewPaddingOf(c).bottom,
              ),
              children: [
                _overviewHeader(c),
                const SizedBox(height: 8),
                _overviewPeriodRow(c),
                const SizedBox(height: 4),
                if (failed)
                  SizedBox(
                    height: 320,
                    child: Center(
                      child: CupertinoButton(
                        key: const ValueKey('stats-overview-retry'),
                        onPressed: _refresh,
                        child: const Text('无法读取阅读统计，点此重试'),
                      ),
                    ),
                  )
                else if (view == null) ...[
                  const SizedBox(height: 84),
                  _overviewDateRow(c, earliest),
                  const SizedBox(
                    height: 280,
                    child: Center(child: CupertinoActivityIndicator()),
                  ),
                ] else
                  AnimatedOpacity(
                    opacity: loading ? .38 : 1,
                    duration: reduce
                        ? Duration.zero
                        : const Duration(milliseconds: 120),
                    curve: Curves.easeOut,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _overviewContent(c, view, earliest),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
