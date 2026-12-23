part of '../main.dart';

typedef _OpenStatsRecord = Future<void> Function(String, RowData, bool);

enum _RecordKind {
  bookmark('书签'),
  highlight('高亮'),
  note('笔记');

  const _RecordKind(this.title);
  final String title;
}

typedef _ArchiveBook = ({String id, String label, String searchKey});

/// The original book filter, with a searchable command-style list. Opening it
/// never raises the keyboard automatically, so the unfiltered list stays usable.
class _ArchiveBookPicker extends StatefulWidget {
  const _ArchiveBookPicker(this.available, this.selected);
  final List<_ArchiveBook> available;
  final String? selected;

  @override
  State<_ArchiveBookPicker> createState() => _ArchiveBookPickerState();
}

class _ArchiveBookPickerState extends State<_ArchiveBookPicker> {
  final _query = TextEditingController();
  final _scroll = ScrollController();
  String _needle = '';

  List<_ArchiveBook> _results() => _needle.isEmpty
      ? widget.available
      : [
          for (final book in widget.available)
            if (book.searchKey.contains(_needle)) book,
        ];

  void _choose(String id) {
    Navigator.pop(context, id);
  }

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Widget _body(BuildContext context) {
    final results = _results();
    final all = _needle.isEmpty;
    return CustomScrollView(
      controller: _scroll,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: LeafSpacing.gutter),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '按图书查看',
                        style: LeafTypography.sheetTitle,
                      ),
                    ),
                    CupertinoButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('关闭'),
                    ),
                  ],
                ),
                CupertinoSearchTextField(
                  key: const ValueKey('favorites-book-search'),
                  controller: _query,
                  placeholder: '搜索书名或作者',
                  onChanged: (value) {
                    final needle = value.trim().toLowerCase();
                    if (needle == _needle) return;
                    if (_scroll.hasClients) _scroll.jumpTo(0);
                    setState(() => _needle = needle);
                  },
                  onSubmitted: (_) {
                    if (!all && results.length == 1) _choose(results.single.id);
                  },
                ),
                const SizedBox(height: LeafSpacing.sm),
              ],
            ),
          ),
        ),
        if (!all && results.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                vertical: LeafSpacing.md,
                horizontal: LeafSpacing.gutter,
              ),
              child: Semantics(
                liveRegion: true,
                child: const Text('没有匹配的图书'),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: LeafSpacing.gutter),
            sliver: SliverList.builder(
              itemCount: results.length + (all ? 1 : 0),
              itemBuilder: (context, index) {
                final (id, title) = all && index == 0
                    ? ('', '全部图书')
                    : (
                        results[index - (all ? 1 : 0)].id,
                        results[index - (all ? 1 : 0)].label,
                      );
                final selected = id == (widget.selected ?? '');
                return Semantics(
                  selected: selected,
                  child: CupertinoListTile(
                    title: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: selected
                        ? const ExcludeSemantics(
                            child: Icon(
                              CupertinoIcons.check_mark,
                              size: 16,
                            ),
                          )
                        : null,
                    onTap: () => _choose(id),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final maxHeight = max(
      0.0,
      mq.size.height - mq.viewPadding.top - mq.viewInsets.bottom - 8,
    );
    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: DecoratedBox(
        decoration: _panelSurface(context),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: min(mq.size.height * .64, maxHeight),
            child: _body(context),
          ),
        ),
      ),
    );
  }
}

