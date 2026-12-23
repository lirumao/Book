part of '../main.dart';

extension _StatsLegacyDetail on _Stats {

  Future<void> goal([int? target]) async {
    final r =
        target ?? await choices(context, ['每日阅读分钟数', '年度读完本数'], title: '阅读目标');
    if (r == null || !mounted) return;
    final k = r == 0 ? 'daily' : 'annual', previous = settings[k];
    final v = await input(context, '设置正整数，输入 0 关闭', '${previous ?? 0}');
    if (!mounted || v == null) return;
    final n = int.tryParse(v);
    if (n == null || n < 0 || n > 9999) {
      await message(context, '请输入 0 至 9999 的整数');
      return;
    }
    if (n == previous) return;
    final existed = settings.containsKey(k);
    settings[k] = n;
    if (!persist()) {
      if (existed) {
        settings[k] = previous;
      } else {
        settings.remove(k);
      }
      await message(context, '目标未保存，原设置已保留');
    }
    if (mounted) _setState(() {});
  }

  Future<void> share(_StatsView view) async {
    if (_exporting || view.period != 3) return;
    _exporting = true;
    try {
      await push(context, _AnnualStatsPrint(view: view, reportKey: fileKey));
    } finally {
      _exporting = false;
    }
  }

  Widget title(String name) => Padding(
    padding: const EdgeInsets.only(top: 32, bottom: 12),
    child: Text(
      name,
      style: const TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        height: 1.25,
      ),
    ),
  );
  Widget stat(String name, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(name, style: _statsCaption(context, size: 14))),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(
              fontFeatures: LeafTypography.numbers,
              fontSize: 16,
              height: 1.35,
            ),
          ),
        ),
      ],
    ),
  );
  Widget _dates(DateTime earliest) {
    Widget arrow(int dir, IconData glyph) => SizedBox(
      width: 44,
      height: 44,
      child: period == 4
          ? null
          : CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: _canShift(dir, earliest)
                  ? () => shift(dir, earliest)
                  : null,
              child: Icon(
                glyph,
                size: 17,
                semanticLabel: dir < 0 ? '上一期' : '下一期',
              ),
            ),
    );
    return Column(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: SizedBox(
            width: double.infinity,
            child: CupertinoSlidingSegmentedControl<int>(
              key: const ValueKey('stats-periods'),
              padding: const EdgeInsets.all(3),
              groupValue: period,
              onValueChanged: (v) {
                if (v != null && v != period) {
                  if (!MediaQuery.disableAnimationsOf(context))
                    leafHaptics.play(LeafHapticIntent.optionToggle);
                  _go(v, _last[v] ?? at);
                }
              },
              children: {
                for (final (i, label) in ['日', '周', '月', '年', '全部'].indexed)
                  i: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: period == i
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ),
              },
            ),
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              arrow(-1, CupertinoIcons.chevron_left),
              Expanded(
                child: CupertinoButton(
                  padding: EdgeInsets.zero,
                  onPressed: period == 4 ? null : () => _pick(earliest),
                  child: Text(
                    _statsPeriodLabel(period, at),
                    key: const ValueKey('stats-date-range'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: LeafColors.foreground.resolveFrom(context),
                      fontFeatures: LeafTypography.numbers,
                      fontSize: 15,
                    ),
                  ),
                ),
              ),
              arrow(1, CupertinoIcons.chevron_right),
            ],
          ),
        ),
      ],
    );
  }

  void _drill(_StatsView v, int i) {
    if (i < 0 || i >= v.bars.length) return;
    final initial = switch (v.period) {
      1 || 2 => _civilAdd(v.firstBar, i),
      3 => DateTime(v.firstBar.year, i + 1),
      4 =>
        v.byYear
            ? DateTime(v.firstBar.year + i)
            : DateTime(v.firstBar.year, v.firstBar.month + i),
      _ => v.anchor,
    };
    if (initial.isAfter(_today)) return;
    switch (v.period) {
      case 1:
      case 2:
        day(dateKey(initial));
        break;
      case 3:
        _go(2, initial, top: true);
        break;
      case 4:
        _go(v.byYear ? 3 : 2, initial, top: true);
        break;
    }
  }

  List<(String, List<(int, String)>)> _metrics(_StatsView v) {
    final r = v.part;
    final global = widget.id == null;
    return [
      if (v.period != 0) ('阅读天数', [(r.days.length, '天')]),
      if (v.period != 0)
        ('阅读日日均', _durationParts(r.days.isEmpty ? 0 : r.ms ~/ r.days.length)),
      if (global) ('阅读书目', [(r.volumes.length, '本')]),
      ('读完书目', [(r.finished, '本')]),
      if (v.period == 0) ('高亮与批注', [(r.annotations, '条')]),
    ];
  }

  Widget _data(_StatsView v) {
    final s = v.scope, r = v.part, now = _today, id = widget.id, m = books[id];
    final today = s.days[dateKey(now)] ?? 0, st = s.streaks(dateKey(now));
    final annual = (settings['annual'] as int?) ?? 0,
        daily = (settings['daily'] as int?) ?? 0;
    final earliest = _earliest(s, now);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (id != null && m != null) ...[
          Row(
            children: [
              SizedBox(width: 54, child: cover(id, hero: false)),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  _statsBookDisplayTitle(id),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
        ],
        Text('阅读时长', style: _statsCaption(context, size: 14)),
        _EditorialSummary(
          key: const ValueKey('editorial-total-slot'),
          elapsed: r.ms > 0 ? r.ms : null,
        ),
        const SizedBox(height: 24),
        Text(switch (v.period) {
          0 => '当日阅读时段',
          1 => '每日阅读时长',
          2 => '每日阅读时长',
          3 => '每月阅读时长',
          _ => v.byYear ? '历年阅读趋势' : '历月阅读趋势',
        }, style: _statsCaption(context, size: 14)),
        const SizedBox(height: 8),
        if (v.bars.isNotEmpty)
          KeyedSubtree(
            key: const ValueKey('editorial-chart-slot'),
            child: _EditorialHistogram(
              period: v.period,
              start: v.firstBar,
              bars: v.bars,
              allByYear: v.byYear,
              open: (i) => _drill(v, i),
            ),
          ),
        if (v.bars.isEmpty)
          SizedBox(
            height: 56,
            child: Center(child: Text('暂无阅读记录', style: _statsCaption(context))),
          ),
        const SizedBox(height: 24),
        _EditorialMetrics(entries: _metrics(v)),
        if (v.period == 0 && widget.id == null && r.finished > 0)
          CupertinoButton(
            alignment: Alignment.centerLeft,
            padding: EdgeInsets.zero,
            onPressed: () => _showFinished(dateKey(v.anchor)),
            child: const Text('查看当日读完的书目'),
          ),
        if (v.period != 0) stat('高亮与批注', '${r.annotations} 条'),
        const SizedBox(height: 32),
        _EditorialCalendar(
          key: ValueKey(('calendar', v.period, dateKey(v.anchor))),
          period: v.period,
          start: _statsStart(v.period, v.anchor),
          reference: v.anchor,
          earliest: earliest,
          calendarIdentity: s.days,
          dayMillis: (d) => s.days[dateKey(d)] ?? 0,
          onHistory: () => _showStatsHistory(
            context,
            projection: _projection,
            id: id,
            changed: _refresh,
          ),
          onDay: (d) => _showStatsDay(
            context,
            projection: _projection,
            id: id,
            date: d,
            changed: _refresh,
          ),
        ),
        if (v.period == 3)
          CupertinoButton(
            key: const ValueKey('stats-export-annual'),
            padding: const EdgeInsets.symmetric(vertical: 8),
            onPressed: () => share(v),
            child: const Text('导出年度阅读档案'),
          ),
        if (id == null) ...[
          title('个人记录'),
          stat('截至今天连续阅读', '${st.current} 天'),
          stat('历史最长连续阅读', '${st.longest} 天'),
          stat('正在阅读', '${s.activeBooks} 本'),
          _EditorialGoal(
            key: const ValueKey('stats-daily-goal'),
            label: '今天的阅读目标',
            unit: '分钟',
            value: today ~/ 60000,
            actualMillis: today,
            goal: daily,
            fraction: daily > 0 ? today / (daily * 60000) : 0,
            onEdit: () => goal(0),
          ),
          _EditorialGoal(
            key: const ValueKey('stats-annual-goal'),
            label: '${now.year} 年度目标',
            unit: '本',
            value: s.annualFinished(now.year),
            goal: annual,
            fraction: annual > 0 ? s.annualFinished(now.year) / annual : 0,
            onEdit: () => goal(1),
          ),
          if (r.ranking.isNotEmpty) ...[
            title('阅读排行'),
            for (final (i, k) in r.ranking.take(3).indexed)
              _EditorialRank(
                key: ValueKey('stats-rank-$k'),
                rank: i + 1,
                id: k,
                millis: r.volumes[k]!,
                peak: r.volumes[r.ranking.first]!,
                onOpen: () => _openBook(k),
              ),
            if (r.ranking.length > 3)
              CupertinoButton(
                key: const ValueKey('stats-rank-all'),
                onPressed: () => _showStatsRank(
                  context,
                  projection: _projection,
                  at: v.anchor,
                  period: v.period,
                  openRecord: widget.openRecord,
                  changed: _refresh,
                ),
                child: const Text('查看全部排行'),
              ),
          ],
        ] else if (m != null) ...[
          title('全书进度'),
          ..._bookFacts(m, s),
        ],
        if (!widget.embedded)
          CupertinoListTile(
            key: const ValueKey('stats-records-entry'),
            leading: const Icon(CupertinoIcons.bookmark),
            title: const Text('阅读收藏'),
            subtitle: Text('书签、高亮与笔记', style: _statsCaption(context)),
            trailing: const CupertinoListTileChevron(),
            onTap: () => push(
              context,
              _StatsRecords(initialBook: id, openRecord: widget.openRecord),
            ),
          ),
        if (id == null && s.questionable > 0)
          Text(
            '${s.questionable} 条异常或重复记录未计入，原始记录已保留',
            style: _statsCaption(context),
          ),
        const SizedBox(height: 12),
        Text('时长和覆盖量按页面停留估算，不代表逐字读完。', style: _statsCaption(context)),
      ],
    );
  }

  Future<void> _showFinished(String d) async {
    final ids =
        books.entries
            .where(
              (e) =>
                  ((e.value as Map)['finishes'] as List?)?.contains(d) == true,
            )
            .map((e) => e.key as String)
            .toList()
          ..sort((a, b) {
            final c = (books[a]['title'] as String).compareTo(
              books[b]['title'] as String,
            );
            return c == 0 ? a.compareTo(b) : c;
          });
    final id = await Navigator.of(context).push<String>(
      CupertinoPageRoute<String>(
        builder: (_) => CupertinoPageScaffold(
          navigationBar: CupertinoNavigationBar(
            transitionBetweenRoutes: false,
            middle: Text('$d 读完'),
          ),
          child: SafeArea(
            child: ListView.builder(
              itemCount: ids.length,
              itemBuilder: (c, i) => CupertinoListTile(
                title: Text(books[ids[i]]['title'] as String),
                trailing: const CupertinoListTileChevron(),
                onTap: () => Navigator.of(c).pop(ids[i]),
              ),
            ),
          ),
        ),
      ),
    );
    if (mounted && id != null) await _openBook(id);
  }

  Future<void> _openBook(String id) async {
    final first = await historyRevision();
    if (!mounted) return;
    await push(context, Stats(id, openRecord: widget.openRecord));
    if (!mounted) return;
    final last = await historyRevision();
    if (mounted && last != first) _refresh();
  }

  List<Widget> _bookFacts(Map m, ReadingScope s) {
    final n = m['length'] as int? ?? 0, p = m['pos'] as int? ?? 0;
    String pct(int i) => n <= 0 ? '—' : '${(100 * i.clamp(0, n) / n).round()}%';
    return [
      stat('当前位置', pct(p)),
      stat('估算覆盖', pct(s.coverage)),
      if (m['furthest'] is int) stat('最远到达', pct(m['furthest'] as int)),
      stat('翻页', '${m['turns'] ?? 0} 次'),
      if (s.dates.isNotEmpty) ...[
        stat('首次阅读', s.dates.first),
        stat('最近阅读', s.dates.last),
      ],
      if (m['done'] != null) stat('读完日期', m['done'].toString()),
      stat('读完次数', '${(m['finishes'] as List?)?.length ?? 0} 次'),
      if (s.ms >= 600000 && s.coverage > 0 && m['type'] != 'pdf') ...[
        stat('估算速度', '约 ${(60000 * s.coverage / s.ms).round()} UTF-16 单元/分'),
        stat('预计剩余', duration((s.ms * max(0, n - p) / s.coverage).round())),
      ],
    ];
  }

  Widget _buildLegacy(BuildContext c) {
    final now = _today;
    return CupertinoPageScaffold(
      backgroundColor: LeafColors.appSurface.resolveFrom(c),
      navigationBar: widget.embedded
          ? null
          : CupertinoNavigationBar(
              transitionBetweenRoutes: false,
              middle: Text(widget.id == null ? '阅读统计' : '阅读档案'),
            ),
      child: SafeArea(
        bottom: !widget.embedded,
        child: FutureBuilder<_StatsView>(
          future: _load(now),
          builder: (c, snap) {
            final data = snap.data,
                loading = snap.connectionState != ConnectionState.done;
            return ListView(
              controller: _statsScroll,
              padding: EdgeInsets.fromLTRB(
                24,
                8,
                24,
                widget.embedded ? 124 + MediaQuery.viewPaddingOf(c).bottom : 48,
              ),
              children: [
                _dates(_earliest(data?.scope, now)),
                const SizedBox(height: 10),
                if (snap.hasError)
                  Center(
                    child: CupertinoButton(
                      onPressed: _refresh,
                      child: const Text('无法读取阅读统计，点此重试'),
                    ),
                  )
                else if (data == null)
                  const SizedBox(
                    height: 120,
                    child: Center(child: CupertinoActivityIndicator()),
                  )
                else
                  ExcludeSemantics(
                    excluding: loading,
                    child: IgnorePointer(
                      ignoring: loading,
                      child: Stack(
                        children: [
                          Opacity(
                            opacity: loading ? 0.35 : 1.0,
                            child: _data(data),
                          ),
                          if (loading)
                            const Positioned(
                              top: 4,
                              right: 0,
                              child: CupertinoActivityIndicator(),
                            ),
                        ],
                      ),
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
