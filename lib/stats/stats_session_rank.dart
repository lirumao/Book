part of '../main.dart';

class _ReadingSessionPage extends StatefulWidget {
  const _ReadingSessionPage({required this.scope, required this.session});
  final ReadingScope scope;
  final ReadingSessionSummary session;
  @override
  State<_ReadingSessionPage> createState() => _ReadingSessionPageState();
}

class _ReadingSessionPageState extends State<_ReadingSessionPage> {
  bool _busy = false, _expanded = false;
  Future<void> _action(List<Map> targets, bool whole) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (await choices(
                context,
                [whole ? '删除整次阅读' : '删除此条原始记录'],
                title: whole ? '整次阅读操作' : '原始记录操作',
                danger: 0,
              ) !=
              0 ||
          !mounted)
        return;
      final count = await physicalDeleteCount(
        widget.scope,
        targets,
        includingExactDuplicates: whole,
      );
      if (!mounted) return;
      if (count < targets.length ||
          count == 0 ||
          (!whole && count != targets.length)) {
        await message(context, '记录已变化，请返回重开');
        return;
      }
      final ms = targets.fold<int>(0, (n, r) => n + (r['ms'] as int));
      final yes = await showCupertinoDialog<bool>(
        context: context,
        builder: (dialog) => CupertinoAlertDialog(
          title: Text(whole ? '删除这次阅读？' : '删除这条原始记录？'),
          content: Text(
            '''将删除 $count 条原始记录，实际阅读 ${_readingDetail(ms)}。${whole ? '包含与本次有效记录计时签名相同的存档副本。副本不重复计时。' : '只删除选定记录；如有计时签名相同的副本，剩余副本仍会显示。'}''',
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('取消'),
            ),
            CupertinoDialogAction(
              key: const ValueKey('stats-delete-confirm'),
              isDestructiveAction: true,
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('确认删除'),
            ),
          ],
        ),
      );
      if (yes != true || !mounted) return;
      await deleteSessionRows(
        widget.scope,
        targets,
        includingExactDuplicates: whole,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) await message(context, '记录已变化或保存失败。未完成删除，请返回刷新。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final s = widget.session;
    return CupertinoPageScaffold(
      key: const ValueKey('stats-session-page'),
      navigationBar: CupertinoNavigationBar(
        transitionBetweenRoutes: false,
        middle: const Text('一次阅读'),
        trailing: KeyedSubtree(
          key: const ValueKey('stats-session-actions'),
          child: icon(
            CupertinoIcons.ellipsis,
            '整次阅读操作',
            _busy ? null : () => _action(s.rows, true),
          ),
        ),
      ),
      child: SafeArea(
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
          itemCount: 1 + (_expanded ? s.rows.length : 0),
          itemBuilder: (c, i) {
            if (i == 0)
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _historyTitle(s.id),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  _archiveInfo(
                    c,
                    '${_historyDayLabel(s.day)}　${_historySpan(s.start, s.end, s.offset)}',
                  ),
                  Text(
                    '实际阅读 ${_readingDetail(s.ms)}',
                    style: const TextStyle(
                      fontFeatures: LeafTypography.numbers,
                    ),
                  ),
                  _archiveButton(
                    _expanded ? '收起原始记录' : '查看 ${s.count} 条原始记录',
                    () => setState(() => _expanded = !_expanded),
                    key: const ValueKey('stats-raw-toggle'),
                  ),
                ],
              );
            final r = s.rows[i - 1], start = r['t'] as int, ms = r['ms'] as int;
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _historySpan(
                            start,
                            start + ms,
                            r['tzOffsetMs'] as int?,
                          ),
                          style: const TextStyle(
                            fontSize: 16,
                            fontFeatures: LeafTypography.numbers,
                          ),
                        ),
                        Text(_readingDetail(ms), style: _statsCaption(c)),
                      ],
                    ),
                  ),
                  KeyedSubtree(
                    key: ValueKey('stats-raw-actions-${r['rid']}'),
                    child: icon(
                      CupertinoIcons.ellipsis,
                      '此条原始记录操作',
                      _busy ? null : () => _action([r], false),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ReadingRankPage extends StatefulWidget {
  const _ReadingRankPage({
    required this.projection,
    required this.period,
    required this.at,
    this.openRecord,
    this.overview = false,
  });
  final ReadingStatsProjection projection;
  final DateTime at;
  final int period;
  final _OpenStatsRecord? openRecord;
  final bool overview;
  @override
  State<_ReadingRankPage> createState() => _ReadingRankPageState();
}

typedef _RankData = ({
  ReadingScope scope,
  Map<String, int> volumes,
  List<String> sorted,
});

class _ReadingRankPageState extends State<_ReadingRankPage> {
  late int _period;
  late DateTime _at;
  late Future<_RankData> _pending;
  final _scroll = ScrollController();
  final _search = TextEditingController();
  String _needle = '';
  List<String> _filtered = const [];
  List<String>? _lastSorted;
  String? _lastNeedle;
  bool _opening = false;
  @override
  void initState() {
    super.initState();
    _at = widget.at;
    _period = widget.period;
    _pending = _read();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<_RankData> _read() async {
    final p = _period, at = _at;
    final scope = await _historyScope(widget.projection, null);
    final low = p == 4 ? '0001-01-01' : dateKey(_statsStart(p, at));
    final high = p == 4 ? '9999-99-99' : dateKey(_statsEnd(p, at));
    final summary = await scope.summary(low, high);
    final volumes = summary.volumes;
    final sorted = summary.ranking;
    return (scope: scope, volumes: volumes, sorted: sorted);
  }

  void _reload({bool jump = true}) {
    if (!mounted) return;
    if (jump && _scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _pending = _read();
    });
  }

  Future<void> _pick(ReadingScope? scope) async {
    final now = DateTime.now(), first = _historyFirstDate(scope);
    var initial = _at;
    if (initial.isAfter(now)) initial = now;
    if (initial.isBefore(first)) initial = first;
    final d = await _pickStatsDate(
      context,
      initial: initial,
      first: first,
      last: now,
      precision: _period == 3
          ? 2
          : _period == 2
          ? 1
          : 0,
      recordDays: scope?.days,
    );
    if (d != null && mounted) {
      _at = d;
      _reload();
    }
  }

  Future<void> _book(String id, int revision) async {
    if (_opening || books[id] is! Map) return;
    _opening = true;
    try {
      await push<void>(context, Stats(id, openRecord: widget.openRecord));
      if (!mounted) return;
      final latest = await _archiveRevision();
      if (mounted && (latest == null || revision != latest))
        _reload(jump: false);
    } finally {
      _opening = false;
    }
  }

  String _titleFor(String id) =>
      widget.overview ? _statsBookDisplayTitle(id) : _historyTitle(id);

  @override
  Widget build(BuildContext c) => CupertinoPageScaffold(
    key: const ValueKey('stats-rank-page'),
    navigationBar: _archiveBar(widget.overview ? '读过的书' : '阅读排行'),
    child: SafeArea(
      child: FutureBuilder<_RankData>(
        future: _pending,
        builder: (c, snap) {
          final loaded =
              snap.connectionState == ConnectionState.done && !snap.hasError
              ? snap.data
              : null;
          final sorted = loaded?.sorted;
          if (!identical(sorted, _lastSorted) || _lastNeedle != _needle) {
            _lastSorted = sorted;
            _lastNeedle = _needle;
            _filtered = sorted == null
                ? const []
                : _needle.isEmpty
                ? sorted
                : [
                    for (final id in sorted)
                      if ('${_titleFor(id)} ${books[id]?['author'] ?? ''}'
                          .toLowerCase()
                          .contains(_needle))
                        id,
                  ];
          }
          return ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
            itemCount: 2 + _filtered.length,
            itemBuilder: (c, i) {
              if (i == 0)
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!widget.overview) ...[
                      CupertinoSlidingSegmentedControl<int>(
                        groupValue: _period,
                        children: const {
                          0: Text('日'),
                          1: Text('周'),
                          2: Text('月'),
                          3: Text('年'),
                          4: Text('全部'),
                        },
                        onValueChanged: (v) {
                          if (v != null && v != _period) {
                            leafHaptics.play(LeafHapticIntent.optionToggle);
                            _period = v;
                            _reload();
                          }
                        },
                      ),
                      if (_period != 4)
                        _archiveButton(
                          _statsPeriodLabel(_period, _at),
                          () => _pick(loaded?.scope),
                        ),
                    ] else
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          _statsPeriodLabel(_period, _at),
                          style: _statsCaption(c, size: 14),
                        ),
                      ),
                    const SizedBox(height: 12),
                    CupertinoSearchTextField(
                      controller: _search,
                      placeholder: '搜索书名或作者',
                      onChanged: (v) {
                        if (_scroll.hasClients) _scroll.jumpTo(0);
                        setState(() => _needle = v.trim().toLowerCase());
                      },
                    ),
                    if (!widget.overview) _archiveInfo(c, '线长表示与本期榜首的时长之比'),
                  ],
                );
              if (i == 1) {
                if (snap.hasError)
                  return _archiveButton('加载失败，重试', () => _reload(jump: false));
                if (loaded == null)
                  return const Center(child: CupertinoActivityIndicator());
                if (_filtered.isEmpty)
                  return _archiveInfo(
                    c,
                    _needle.isEmpty ? '本期没有阅读记录' : '没有匹配的图书',
                  );
                return const SizedBox.shrink();
              }
              final id = _filtered[i - 2];
              if (widget.overview) {
                final exists = _statsBookHasMeta(id);
                return _OverviewBookRow(
                  key: ValueKey('stats-full-rank-$id'),
                  id: id,
                  millis: loaded!.volumes[id]!,
                  onOpen: exists
                      ? () => _book(id, loaded.scope.revision)
                      : null,
                );
              }
              return _EditorialRank(
                key: ValueKey('stats-full-rank-$id'),
                id: id,
                millis: loaded!.volumes[id]!,
                peak: loaded.volumes[loaded.sorted.first]!,
                rank: _rankFor(id, loaded),
                onOpen: () => _book(id, loaded.scope.revision),
              );
            },
          );
        },
      ),
    ),
  );
  List<String>? _indexed;
  Map<String, int> _ranks = const {};
  int _rankFor(String id, _RankData s) {
    if (!identical(_indexed, s.sorted)) {
      _indexed = s.sorted;
      _ranks = {for (int i = 0; i < s.sorted.length; i++) s.sorted[i]: i + 1};
    }
    return _ranks[id]!;
  }
}

class _OverviewBookRow extends StatelessWidget {
  const _OverviewBookRow({
    super.key,
    required this.id,
    required this.millis,
    this.onOpen,
  });
  final String id;
  final int millis;
  final VoidCallback? onOpen;
  @override
  Widget build(BuildContext c) {
    final exists = _statsBookHasMeta(id);
    final title = _statsBookDisplayTitle(id);
    final foreground = LeafColors.foreground.resolveFrom(c);
    final enabled = exists && onOpen != null;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: exists ? foreground : LeafColors.muted.resolveFrom(c),
                  fontSize: 16,
                  height: 1.35,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(_statsDuration(millis), style: _statsCaption(c, size: 14)),
          ],
        ),
      ),
    );
    return Semantics(
      button: enabled,
      enabled: enabled,
      label: '$title，${_readingDetail(millis)}${exists ? '' : '，已移除的书籍'}',
      onTap: enabled ? onOpen : null,
      child: ExcludeSemantics(
        child: enabled
            ? GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onOpen,
                child: row,
              )
            : row,
      ),
    );
  }
}
