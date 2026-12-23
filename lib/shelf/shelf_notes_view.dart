part of '../main.dart';

String annotationNote(RowData row) =>
    row['note'] is String ? (row['note'] as String).trim() : '';
bool annotationHasNote(RowData row) => annotationNote(row).isNotEmpty;

String chapterAt(NavigationIndex? navigation, int? offset) {
  if (navigation == null || offset == null || offset < 0) return '';
  final i = navigation.current(offset);
  return i < 0 ? '' : directoryDisplayTitle(navigation.entries[i].label);
}

enum _BookAction { archive, notes, rename, collection, finish, cover, remove }

class BookNotes extends StatefulWidget {
  const BookNotes(this.id, {super.key});
  final String id;

  @override
  State<BookNotes> createState() => _BookNotes();
}

class _BookNotes extends State<BookNotes> {
  int filter = 0;
  static bool under(RowData a) => a['color'] == 5;
  static bool noted(RowData a) => annotationHasNote(a);

  @override
  Widget build(BuildContext context) {
    final book = books[widget.id] as RowData;
    final source = (book['marks'] as List? ?? const [])
        .whereType<RowData>()
        .toList()
        .reversed;
    final highlights = source.where((a) => !under(a) && !noted(a)).length;
    final underlines = source.where((a) => under(a) && !noted(a)).length;
    final notes = source.where(noted).length;
    final rows = source
        .where(
          (a) => switch (filter) {
            1 => !under(a) && !noted(a),
            2 => under(a) && !noted(a),
            3 => noted(a),
            _ => true,
          },
        )
        .toList();
    return CupertinoPageScaffold(
      navigationBar: const CupertinoNavigationBar(
        middle: Text('高亮与批注'),
        previousPageTitle: '书库',
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    book['title'] as String,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  label(
                    '高亮 $highlights · 下划线 $underlines · 批注 $notes',
                    size: 14,
                  ),
                  const SizedBox(height: 14),
                  CupertinoSlidingSegmentedControl<int>(
                    groupValue: filter,
                    children: const {
                      0: Text('全部'),
                      1: Text('高亮'),
                      2: Text('下划线'),
                      3: Text('笔记'),
                    },
                    onValueChanged: (value) {
                      if (value != null) {
                        leafSound.play(
                          Cue.select,
                          const SoundPlayOptions(emphasis: Emphasis.subtle),
                        );
                        leafHaptics.play(LeafHapticIntent.optionToggle);
                        setState(() => filter = value);
                      }
                    },
                  ),
                ],
              ),
            ),
            Expanded(
              child: rows.isEmpty
                  ? Center(
                      child: label(
                        source.isEmpty ? '这本书还没有高亮或批注' : '这个分类暂时没有内容',
                      ),
                    )
                  : ListView.builder(
                      itemCount: rows.length,
                      padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
                      itemBuilder: (_, i) {
                        final a = rows[i];
                        final color = (a['color'] as int? ?? 0).clamp(0, 5);
                        final available = a['anchorPending'] != true;
                        final foreground = CupertinoColors.label.resolveFrom(
                          context,
                        );
                        final quote = a['q'] as String? ?? '';
                        final chapter = available
                            ? chapterAt(
                                _opened[widget.id]?.navigation,
                                a['a'] as int?,
                              )
                            : '';
                        final metadata = [
                          chapter,
                          a['day'] as String? ?? '',
                        ].where((v) => v.isNotEmpty).join(' · ');
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(0, 16, 0, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    under(a)
                                        ? CupertinoIcons.underline
                                        : CupertinoIcons.circle_fill,
                                    size: 12,
                                    color: color == 5
                                        ? readerUnderline
                                        : inks[color],
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      metadata,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontFeatures: LeafTypography.numbers,
                                        color: LeafColors.muted.resolveFrom(
                                          context,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              if (noted(a)) ...[
                                Text(
                                  annotationNote(a),
                                  style: TextStyle(
                                    fontSize: 17,
                                    height: 1.45,
                                    fontWeight: FontWeight.w600,
                                    color: foreground,
                                  ),
                                ),
                                const SizedBox(height: 6),
                              ],
                              Text(
                                quote,
                                maxLines: 7,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: noted(a) ? 14 : 16,
                                  height: 1.48,
                                  color: noted(a)
                                      ? LeafColors.muted.resolveFrom(context)
                                      : foreground,
                                ),
                              ),
                              SizedBox(
                                width: double.infinity,
                                child: Wrap(
                                  alignment: WrapAlignment.end,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    _QuoteCopy(key: ObjectKey(a), quote: quote),
                                    if (available)
                                      CupertinoButton(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                        ),
                                        onPressed: () {
                                          leafSound.play(
                                            Cue.navigate,
                                            const SoundPlayOptions(
                                              direction: Direction.back,
                                              emphasis: Emphasis.subtle,
                                            ),
                                          );
                                          leafHaptics.play(
                                            LeafHapticIntent.chapterJump,
                                          );
                                          Navigator.pop(context, a);
                                        },
                                        child: const Text(
                                          '查看原文',
                                          style: TextStyle(fontSize: 14),
                                        ),
                                      )
                                    else
                                      label('待重新定位', size: 12),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

