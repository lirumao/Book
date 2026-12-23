part of 'main.dart';

final _chapterPrefix = RegExp(
  r'^(第[0-9０-９〇零一二三四五六七八九十百千万萬亿億两兩壹贰叁肆伍陆柒捌玖拾佰仟]+[章节節卷回部篇])\s*(\S.*)$',
  dotAll: true,
);
String directoryDisplayTitle(String raw) {
  final match = _chapterPrefix.firstMatch(raw);
  if (match == null) return raw;
  return '${match[1]}　${match[2]!.trimRight()}';
}

/// Fixed, text-scale aware row extents let the first layout begin at the
/// active heading. No post-frame jump, render-all, or full-book pagination.
class _ReaderToc extends StatefulWidget {
  const _ReaderToc({
    required this.index,
    required this.offset,
    required this.open,
    required this.pageLabel,
  });
  final NavigationIndex index;
  final int offset;
  final ValueChanged<int> open;
  final String? Function(int) pageLabel;

  @override
  State<_ReaderToc> createState() => _ReaderTocState();
}

class _ReaderTocState extends State<_ReaderToc> {
  late final current = widget.index.current(widget.offset);
  late final Set<int> expanded = widget.index.ancestorsOf(current).toSet();
  late List<int> rows = widget.index.rows(expanded);
  ScrollController? _scroll;
  Timer? _searchTimer;
  String filter = '';

  @override
  void dispose() {
    _searchTimer?.cancel();
    _scroll?.dispose();
    super.dispose();
  }

  void _filter(String value) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 100), () {
      if (!mounted) return;
      final query = value.trim().toLowerCase();
      setState(() {
        filter = query;
        rows = query.isEmpty
            ? widget.index.rows(expanded)
            : [
                for (var i = 0; i < widget.index.entries.length; i++)
                  if (widget.index.entries[i].label.toLowerCase().contains(
                    query,
                  ))
                    i,
              ];
      });
      if (_scroll?.hasClients ?? false) _scroll!.jumpTo(0);
    });
  }

  void _toggle(int i) {
    setState(() {
      if (!expanded.remove(i)) expanded.add(i);
      rows = widget.index.rows(expanded);
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.textScalerOf(context).scale(16);
    final extent = max(52.0, size * 2.5 + LeafSpacing.sm).ceilToDouble();
    final index = widget.index;
    final blue = CupertinoDynamicColor.resolve(LeafColors.accent, context);
    final dark = CupertinoTheme.brightnessOf(context) == Brightness.dark;
    final activeInk = dark ? const Color(0xffabcaff) : blue;
    final ink = CupertinoColors.label.resolveFrom(context);
    return Column(
      children: [
        if (index.entries.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: LeafSpacing.xs),
            child: CupertinoSearchTextField(
              placeholder: '搜索章节',
              borderRadius: BorderRadius.circular(14),
              padding: const EdgeInsetsDirectional.fromSTEB(6, 10, 8, 10),
              onChanged: _filter,
            ),
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final focus = rows.indexOf(current);
              final maxScroll = max(0.0, rows.length * extent - box.maxHeight);
              final target = focus < 0
                  ? 0.0
                  : ((focus + .5) * extent - box.maxHeight / 2).clamp(
                      0.0,
                      maxScroll,
                    );
              _scroll ??= ScrollController(
                initialScrollOffset: target.toDouble(),
              );
              if (rows.isEmpty) {
                return Center(child: label(filter.isEmpty ? '暂无目录' : '没有找到章节'));
              }
              return CupertinoScrollbar(
                controller: _scroll,
                child: ListView.builder(
                  key: const ValueKey('reader-toc-list'),
                  controller: _scroll,
                  physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics(),
                  ),
                  padding: EdgeInsets.zero,
                  itemCount: rows.length,
                  itemExtent: extent,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  itemBuilder: (context, at) {
                    final i = rows[at], entry = index.entries[i];
                    final children = filter.isEmpty && index.hasChildren(i);
                    final active = i == current;
                    final offset = entry.offset;
                    final folio = offset == null
                        ? null
                        : widget.pageLabel(offset);
                    final indent = min(4, entry.depth) * LeafSpacing.sm;
                    return Semantics(
                      key: ValueKey('reader-toc-row-$i'),
                      selected: active,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: active
                              ? activeInk.withValues(alpha: dark ? .15 : .075)
                              : null,
                          borderRadius: BorderRadius.circular(LeafSpacing.md),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: CupertinoButton(
                                padding: EdgeInsetsDirectional.only(
                                  start: LeafSpacing.xs + indent,
                                  end: LeafSpacing.xs,
                                ),
                                minimumSize: const Size.square(
                                  LeafSpacing.target,
                                ),
                                onPressed: offset != null
                                    ? () => widget.open(offset)
                                    : children
                                    ? () => _toggle(i)
                                    : null,
                                child: Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: Text.rich(
                                    _tocTitle(
                                      entry.label,
                                      active
                                          ? activeInk
                                          : LeafColors.muted.resolveFrom(
                                              context,
                                            ),
                                      box.maxWidth >= 18 * size,
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontFeatures: LeafTypography.numbers,
                                      color: active
                                          ? activeInk
                                          : offset != null || children
                                          ? ink
                                          : CupertinoColors.tertiaryLabel
                                                .resolveFrom(context),
                                      fontWeight: active
                                          ? FontWeight.w600
                                          : FontWeight.normal,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (offset != null)
                              Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  end: 8,
                                ),
                                child: SizedBox(
                                  width: size * 3.1,
                                  child: Text(
                                    folio ?? '—',
                                    semanticsLabel: folio ?? '页码计算中',
                                    textAlign: TextAlign.end,
                                    maxLines: 1,
                                    style: TextStyle(
                                      color: LeafColors.muted.resolveFrom(
                                        context,
                                      ),
                                      fontSize: 13,
                                      fontFeatures: LeafTypography.numbers,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ),
                            if (children)
                              icon(
                                expanded.contains(i)
                                    ? CupertinoIcons.chevron_down
                                    : CupertinoIcons.chevron_right,
                                expanded.contains(i)
                                    ? '折叠 ${entry.label}'
                                    : '展开 ${entry.label}',
                                () => _toggle(i),
                                size: LeafIconMetrics.auxiliary,
                                color: active ? activeInk : LeafColors.muted,
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

// Use a wider ideographic space for short chapter numbers. This keeps
// the underlying text selectable by accessibility tools as one label.
TextSpan _tocTitle(String raw, Color color, bool roomy) {
  final match = _chapterPrefix.firstMatch(raw);
  if (match == null) return TextSpan(text: raw);
  final number = match[1]!;
  final digits = number.substring(1, number.length - 1);
  final width = digits.codeUnits.fold<double>(
    0,
    (v, c) => v + (c >= 48 && c <= 57 ? .56 : 1),
  );
  return TextSpan(
    children: [
      TextSpan(
        text: number,
        style: TextStyle(
          color: color,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
      ),
      TextSpan(
        text: '　',
        style: TextStyle(letterSpacing: roomy ? max(0.0, 2.3 - width) * 14 : 0),
      ),
      TextSpan(text: match[2]!.trimRight()),
    ],
  );
}
