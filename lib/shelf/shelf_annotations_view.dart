part of '../main.dart';

/// temporary peek; editing metadata never relocates the annotation anchor.
class _ReaderAnnotations extends StatefulWidget {
  const _ReaderAnnotations({
    required this.navigation,
    required this.resolveAnchor,
    required this.list,
    required this.darkPaper,
    required this.onOpen,
    required this.change,
  });
  final NavigationIndex navigation;
  final int? Function(RowData) resolveAnchor;
  final Iterable<RowData> Function() list;
  final bool darkPaper;
  final ValueChanged<int> onOpen;
  final bool Function(RowData, RowData?) change;

  @override
  State<_ReaderAnnotations> createState() => _ReaderAnnotationsState();
}

class _ReaderAnnotationsState extends State<_ReaderAnnotations> {
  bool notes = false;
  bool byLocation = false;
  String query = '';
  RowData? _copiedRow;
  Timer? _clearCopy;

  @override
  void dispose() {
    _clearCopy?.cancel();
    super.dispose();
  }

  int? _anchor(RowData row) => widget.resolveAnchor(row);

  String _chapter(RowData row) {
    final offset = _anchor(row);
    if (offset == null) return '待重新定位';
    return chapterAt(widget.navigation, offset);
  }

  Future<void> _actions(BuildContext trigger, RowData row) async {
    final action = await _noteContextMenu(trigger, [
      '编辑笔记',
      '更换标记颜色',
      '复制原文',
      '删除标记',
      if (annotationHasNote(row)) '删除笔记（保留标记）',
    ]);
    if (!mounted || action == null) return;
    final quote = row['q'] as String? ?? '';
    RowData? changed;
    if (action == 0) {
      final edited = await showGeneralDialog<String>(
        context: context,
        barrierDismissible: true,
        barrierLabel: '关闭笔记',
        barrierColor: const Color(0x18000000),
        pageBuilder: (_, __, ___) => _ReaderNoteEditor(
          null,
          quote,
          row['note'] as String? ?? '',
          widget.darkPaper,
        ),
      );
      if (!mounted || edited == null || edited == row['note']) return;
      changed = {...row, 'note': edited};
    } else if (action == 1) {
      final hue = await choices(context, [...inkLabels, '下划线'], title: '标记颜色');
      if (!mounted || hue == null || hue == row['color']) return;
      changed = {...row, 'color': hue};
    } else if (action == 2) {
      try {
        await Clipboard.setData(ClipboardData(text: quote));
      } on PlatformException {
        if (mounted) await message(context, '无法复制原文，请重试');
        return;
      } on MissingPluginException {
        if (mounted) await message(context, '无法复制原文，请重试');
        return;
      }
      if (!mounted) return;
      _clearCopy?.cancel();
      setState(() => _copiedRow = row);
      _clearCopy = Timer(const Duration(milliseconds: 1600), () {
        if (mounted) setState(() => _copiedRow = null);
      });
      return;
    } else if (action == 4) {
      changed = {...row, 'note': ''};
    } else {
      final confirm = await choices(
        context,
        ['删除高亮或笔记'],
        title: '删除此标记？',
        danger: 0,
      );
      if (!mounted || confirm != 0) return;
    }
    if (changed != null)
      changed['modified'] = DateTime.now().millisecondsSinceEpoch;
    if (widget.change(row, changed)) {
      leafHaptics.play(
        action == 3
            ? LeafHapticIntent.deleteConfirm
            : action == 0
            ? LeafHapticIntent.noteAdd
            : LeafHapticIntent.highlightAdd,
      );
      setState(() {});
    } else if (mounted) {
      leafHaptics.play(LeafHapticIntent.actionFailed);
      await message(context, '无法保存，请检查剩余存储空间');
    }
  }

  @override
  Widget build(BuildContext context) {
    final needle = query.trim().toLowerCase();
    final rows = <({int ordinal, RowData row, String chapter})>[];
    var i = 0;
    for (final row in widget.list()) {
      final ordinal = i++;
      final note = annotationNote(row);
      if (notes != note.isNotEmpty) continue;
      final chapter = _chapter(row);
      final matched =
          needle.isEmpty ||
          '${row['q']}\n$note\n$chapter'.toLowerCase().contains(needle);
      if (matched) rows.add((ordinal: ordinal, row: row, chapter: chapter));
    }
    rows.sort((a, b) {
      if (byLocation) {
        final x = _anchor(a.row), y = _anchor(b.row);
        if (x != y) {
          if (x == null) return 1;
          if (y == null) return -1;
          return x.compareTo(y);
        }
      } else {
        final cmp = (b.row['day'] as String? ?? '').compareTo(
          a.row['day'] as String? ?? '',
        );
        if (cmp != 0) return cmp;
      }
      return b.ordinal.compareTo(a.ordinal);
    });

    final mq = MediaQuery.of(context);
    final height = max(0.0, (mq.size.height - mq.viewInsets.bottom) * .84);
    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: Container(
        height: height,
        padding: const EdgeInsets.fromLTRB(
          LeafSpacing.gutter,
          LeafSpacing.sm,
          LeafSpacing.gutter,
          0,
        ),
        decoration: _panelSurface(context),
        child: SafeArea(
          top: false,
          // A single scroll view also handles tiny keyboard-constrained
          // viewports or large system text without clipping the controls.
          child: CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '高亮与批注',
                            style: LeafTypography.sheetTitle,
                          ),
                        ),
                        CupertinoButton(
                          padding: EdgeInsets.zero,
                          onPressed: () => Navigator.pop(context),
                          child: const Text('完成'),
                        ),
                      ],
                    ),
                    CupertinoSlidingSegmentedControl<bool>(
                      groupValue: notes,
                      children: const {false: Text('高亮'), true: Text('笔记')},
                      onValueChanged: (value) {
                        if (value != null) {
                          leafSound.play(
                            Cue.select,
                            const SoundPlayOptions(emphasis: Emphasis.subtle),
                          );
                          leafHaptics.play(LeafHapticIntent.optionToggle);
                          setState(() => notes = value);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    CupertinoSearchTextField(
                      placeholder: '搜索高亮、笔记或章节',
                      onChanged: (value) {
                        leafSound.typing(query, value);
                        setState(() => query = value);
                      },
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: CupertinoButton(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        onPressed: () async {
                          final result = await choices(context, [
                            '按日期排序',
                            '按位置排序',
                          ], title: '排序');
                          if (mounted && result != null) {
                            setState(() => byLocation = result == 1);
                          }
                        },
                        child: Text(byLocation ? '按位置' : '按日期'),
                      ),
                    ),
                  ],
                ),
              ),
              if (rows.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: label(
                      needle.isNotEmpty
                          ? '未找到匹配内容'
                          : notes
                          ? '暂无笔记'
                          : '暂无高亮',
                    ),
                  ),
                )
              else
                SliverList.builder(
                  itemCount: rows.length,
                  itemBuilder: (_, i) {
                    final entry = rows[i];
                    final row = entry.row;
                    final offset = _anchor(row);
                    final note = annotationNote(row);
                    final ink = LeafColors.foreground.resolveFrom(context);
                    final secondary = LeafColors.muted.resolveFrom(context);
                    final tint = (row['color'] as int? ?? 0).clamp(0, 5);
                    final detail = [
                      entry.chapter,
                      row['day'] as String? ?? '',
                    ].where((s) => s.isNotEmpty).join(' · ');
                    return CupertinoListTile(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      leadingSize: 16,
                      leading: Icon(
                        tint == 5
                            ? CupertinoIcons.underline
                            : CupertinoIcons.circle_fill,
                        size: 12,
                        color: tint == 5 ? readerUnderline : inks[tint],
                      ),
                      title: Text(
                        note.isEmpty ? row['q'] as String? ?? '' : note,
                        maxLines: 5,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: note.isEmpty ? 16 : 17,
                          height: 1.38,
                          color: ink,
                          fontWeight: note.isEmpty
                              ? FontWeight.w400
                              : FontWeight.w600,
                        ),
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (note.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 5),
                              child: Text(
                                row['q'] as String? ?? '',
                                maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  height: 1.42,
                                  color: secondary,
                                ),
                              ),
                            ),
                          if (detail.isNotEmpty)
                            Text(
                              detail,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.5,
                                color: secondary,
                              ),
                            ),
                        ],
                      ),
                      trailing: Builder(
                        builder: (trigger) => icon(
                          identical(_copiedRow, row)
                              ? CupertinoIcons.check_mark
                              : CupertinoIcons.ellipsis,
                          identical(_copiedRow, row) ? '已复制原文，标记操作' : '标记操作',
                          () => _actions(trigger, row),
                          size: 18,
                        ),
                      ),
                      onTap: offset == null
                          ? null
                          : () {
                              leafSound.play(
                                Cue.navigate,
                                const SoundPlayOptions(emphasis: Emphasis.subtle),
                              );
                              leafHaptics.play(LeafHapticIntent.chapterJump);
                              widget.onOpen(offset);
                            },
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
