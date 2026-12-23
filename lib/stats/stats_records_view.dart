part of '../main.dart';

class _StatsRecords extends StatefulWidget {
  const _StatsRecords({
    this.initialBook,
    this.openRecord,
    this.embedded = false,
  });
  final bool embedded;
  final String? initialBook;
  final _OpenStatsRecord? openRecord;

  @override
  State<_StatsRecords> createState() => _StatsRecordsState();
}

class _StatsRecordsState extends State<_StatsRecords> {
  bool opening = false;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _showBook(String id) async {
    if (opening || books[id] is! Map) return;
    opening = true;
    try {
      await push<void>(
        context,
        _StatsRecords(initialBook: id, openRecord: widget.openRecord),
      );
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  Future<void> _pickBook(List<_ArchiveBook> available) async {
    if (opening) return;
    final next = await _bookPanel<String>(
      context: context,
      builder: (_) => _ArchiveBookPicker(available, null),
    );
    if (mounted && next != null && next.isNotEmpty) await _showBook(next);
  }

  Future<void> _open(String id, _SavedRecord item) async {
    final fn = widget.openRecord;
    if (opening || fn == null) return;
    if (books[id]?['hidden'] == true) {
      await message(context, '原书已移除。重新导入同一个文件后，可以从这里跳到原文。');
      return;
    }
    setState(() => opening = true);
    try {
      await fn(id, item.row, item.kind == _RecordKind.bookmark);
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  Map<String, String> _bookCodes(List<_CollectionBook> selected) {
    final byIdentity = <(String, String), List<String>>{};
    for (final book in selected) {
      (byIdentity[(book.title, book.author)] ??= []).add(book.id);
    }
    return {
      for (final ids in byIdentity.values)
        if (ids.length > 1)
          for (final id in ids) id: _bookCode(ids, id),
    };
  }

  String _bookCode(List<String> ids, String id) {
    var length = min(id.length, 8);
    while (length < id.length &&
        ids.any(
          (other) => other != id && other.startsWith(id.substring(0, length)),
        )) {
      length++;
    }
    return id.substring(0, length);
  }

  Widget _overview(BuildContext context) {
    final groups = <_CollectionBook>[];
    var total = 0;
    for (final entry in books.entries) {
      final id = entry.key, data = entry.value;
      if (id is! String || data is! Map) continue;
      final book = _CollectionBook(id, data, _collectionCounts(data));
      if (book.total == 0) continue;
      total += book.total;
      groups.add(book);
    }
    groups.sort((a, b) {
      final cmp = a.title.compareTo(b.title);
      return cmp == 0 ? a.id.compareTo(b.id) : cmp;
    });
    final codes = _bookCodes(groups);
    final titles = <String, int>{};
    for (final book in groups) {
      titles[book.title] = (titles[book.title] ?? 0) + 1;
    }
    final available = <_ArchiveBook>[
      for (final book in groups)
        (
          id: book.id,
          label: [
            book.title,
            if ((titles[book.title] ?? 0) > 1 && book.author.isNotEmpty)
              book.author,
            if (codes[book.id] case final code?) code,
          ].join(' · '),
          searchKey: '${book.title} ${book.author} ${codes[book.id] ?? ''}'
              .toLowerCase(),
        ),
    ];
    final muted = LeafColors.muted.resolveFrom(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            LeafSpacing.gutter,
            8,
            LeafSpacing.gutter,
            12,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  '${groups.length} 本书 · $total 条收藏',
                  key: const ValueKey('favorites-overview-summary'),
                  style: TextStyle(
                    color: muted,
                    fontSize: 13,
                    fontWeight: FontWeight.w400,
                    fontFeatures: LeafTypography.numbers,
                  ),
                ),
              ),
              SizedBox(
                key: const ValueKey('favorites-open-book-picker'),
                width: 48,
                height: 48,
                child: CupertinoButton(
                  minimumSize: const Size.square(48),
                  padding: EdgeInsets.zero,
                  pressedOpacity: LeafMotion.pressOpacity,
                  onPressed: groups.isEmpty ? null : () => _pickBook(available),
                  child: LeafGlyphIcon(
                    LeafGlyph.search,
                    size: 24,
                    color: groups.isEmpty ? muted : LeafColors.brand,
                    semanticLabel: '搜索收藏图书',
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            key: const ValueKey('favorites-books-overview'),
            controller: _scroll,
            padding: EdgeInsets.fromLTRB(
              LeafSpacing.gutter,
              0,
              LeafSpacing.gutter,
              widget.embedded
                  ? 124 + MediaQuery.paddingOf(context).bottom
                  : LeafSpacing.section,
            ),
            itemCount: max(1, groups.length),
            itemBuilder: (context, index) {
              if (groups.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: LeafSpacing.section,
                  ),
                  child: Text(
                    '还没有收藏',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: muted),
                  ),
                );
              }
              final book = groups[index];
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _CollectionBookCard(
                  book,
                  codes[book.id],
                  () => _showBook(book.id),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _detail(BuildContext context, String id, Map book) {
    final saved = _collectRecords(id, book);
    return ListView.builder(
      key: const ValueKey('stats-records-list'),
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(
        LeafSpacing.gutter,
        12,
        LeafSpacing.gutter,
        LeafSpacing.section,
      ),
      itemCount: 1 + max(1, saved.length),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 15),
            child: _CollectionDetailHeader(id, book),
          );
        }
        if (saved.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(LeafSpacing.md),
            child: Center(child: Text('这本书还没有收藏')),
          );
        }
        final item = saved[index - 1];
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _CollectionExcerptCard(
            saved: item,
            hidden: book['hidden'] == true,
            open: item.hasAnchor && !opening && widget.openRecord != null
                ? () => _open(id, item)
                : null,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.initialBook;
    final data = id == null ? null : books[id];
    final canvas = id == null
        ? LeafColors.appSurface.resolveFrom(context)
        : _favoritesCanvas.resolveFrom(context);
    return CupertinoPageScaffold(
      backgroundColor: canvas,
      navigationBar: widget.embedded
          ? null
          : CupertinoNavigationBar(
              backgroundColor: canvas,
              border: null,
              middle: Text(id == null ? '阅读收藏' : '收藏明细'),
              leading: id != null && Navigator.canPop(context)
                  ? const CupertinoNavigationBarBackButton(
                      key: ValueKey('favorites-back-to-books'),
                    )
                  : null,
            ),
      child: SafeArea(
        bottom: !widget.embedded,
        child: id == null
            ? _overview(context)
            : data is Map
            ? _detail(context, id, data)
            : const Center(child: Text('这本书还没有收藏')),
      ),
    );
  }
}
