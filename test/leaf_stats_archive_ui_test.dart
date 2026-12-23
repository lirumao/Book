import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/leaf_stats_fixture.dart';

void seedArchive(StatsFixture f) {
  final today = f.today;
  // 2 分 in the morning plus 4 分 52 秒 later: 6 分 52 秒 in total.
  f.add(1, DateTime(today.year, today.month, today.day, 2, 10), 120000);
  f.add(1, DateTime(today.year, today.month, today.day, 5, 20), 292000);
  final id = f.id(1);
  f.books[id]!.addAll(<String, dynamic>{
    'title': '新民间老八门前传',
    'author': '佚名',
    'type': 'txt',
    'length': 2100,
    'pos': 1722, // 82%
    'furthest': 1743, // 83%
    'turns': 82,
    'finishes': <String>[],
    'marks': [
      for (var i = 0; i < 3; i++) {'day': keyDay(today), 'text': '笔记 $i'},
    ],
  });
}

void seedMultiDay(StatsFixture f) {
  final today = f.today;
  f.add(1, DateTime(today.year, today.month, today.day, 8), 412000);
  for (var i = 1; i <= 4; i++) {
    f.add(1, DateTime(today.year, today.month, today.day - i, 9), 60000);
  }
  f.add(1, DateTime(today.year, today.month - 2, 12, 9), 90000);
  f.add(1, DateTime(today.year - 1, 6, 12, 9), 90000);
  f.books[f.id(1)]!.addAll(<String, dynamic>{
    'title': '置身事内',
    'author': '兰小欢',
    'type': 'txt',
    'length': 4000,
    'pos': 2000,
    'furthest': 2200,
    'turns': 37,
    'finishes': <String>[],
    'marks': <Map<String, dynamic>>[],
  });
}

Future<void> chooseArchive(WidgetTester t, String label) async {
  final page = t.state<ScrollableState>(find.byType(Scrollable).first);
  page.position.jumpTo(0);
  await t.pumpAndSettle();
  const index = {'日': 0, '周': 1, '月': 2, '年': 3, '全部': 4};
  await t.tap(keyOf('stats-archive-period-${index[label]}'));
  await t.pumpAndSettle();
}

int? archivePeriod(WidgetTester t) {
  for (var i = 0; i < 5; i++) {
    final widget = t.widget<Semantics>(keyOf('stats-archive-period-$i'));
    if (widget.properties.selected == true) return i;
  }
  return null;
}

bool semanticsFlag(
  WidgetTester t,
  String key,
  bool? Function(SemanticsProperties) pick,
) => pick(t.widget<Semantics>(keyOf(key)).properties) == true;

String semanticsLabelOf(WidgetTester t, String key) =>
    t.getSemantics(keyOf(key)).label;

String textOfKey(WidgetTester t, String key) {
  final widget = t.widget(keyOf(key));
  if (widget is Text) {
    return widget.data ?? widget.textSpan?.toPlainText() ?? '';
  }
  throw StateError('$key is not a Text widget');
}

String weekdayLabel(DateTime d) => '星期${'一二三四五六日'[d.weekday - 1]}';

double monthMatrixRatio(int year, int month) {
  final firstDay = DateTime(year, month, 1);
  final leading = firstDay.weekday - 1;
  final days = DateTime(year, month + 1, 0).day;
  final rows = ((leading + days) / 7).ceil();
  final height = 19.0 + (rows - 1) * 38.0 + 34.0 + 2.0;
  return height / 320.0;
}

Future<void> capture(WidgetTester t, String filename) async {
  final target = Platform.environment['LEAF_STATS_CAPTURE_DIR'];
  if (target == null || target.isEmpty) return;
  await t.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 120)),
  );
  await t.pumpAndSettle();
  final boundary = t.renderObject<RenderRepaintBoundary>(
    keyOf('qa-stats-screen'),
  );
  await t.pump();
  await t.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    try {
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      final dir = Directory(target);
      if (!dir.existsSync()) dir.createSync(recursive: true);
      File('${dir.path}/$filename.png').writeAsBytesSync(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  });
}

Future<void> captureFull(
  WidgetTester t,
  String filename, {
  required double width,
}) async {
  if ((Platform.environment['LEAF_STATS_CAPTURE_DIR'] ?? '').isEmpty) return;
  final bottom = t.getBottomLeft(keyOf('stats-archive-progress')).dy;
  final height = math.max(640.0, (bottom + 48).ceilToDouble());
  final previous = t.view.physicalSize;
  t.view.physicalSize = Size(width, height);
  await t.pumpAndSettle();
  await capture(t, filename);
  t.view.physicalSize = previous;
  await t.pumpAndSettle();
}

int prefixCount(String prefix) => find
    .byWidgetPredicate((widget) {
      final key = widget.key;
      return key is ValueKey<String> && key.value.startsWith(prefix);
    })
    .evaluate()
    .length;

Future<void> openMenuAction(WidgetTester t, String key) async {
  await tapKey(t, 'stats-archive-more');
  await tapKey(t, key);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('archive renders five scopes with real vector matrices', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    final f = StatsFixture();
    seedArchive(f);
    f.attach();
    await showStats(
      t,
      f,
      width: 390,
      height: 2400,
      bookId: f.id(1),
      embedded: false,
      canPop: true,
    );

    final y = f.now.year, m = f.now.month, d = f.now.day;
    final daysInMonth = DateTime(y, m + 1, 0).day;
    expect(keyOf('stats-archive-page'), findsOneWidget);
    expect(textOfKey(t, 'stats-archive-title'), '阅读档案');
    expect(textOfKey(t, 'stats-archive-book-title'), '新民间老八门前传');
    expect(textOfKey(t, 'stats-archive-book-author'), '佚名');
    expect(
      textOfKey(t, 'stats-archive-book-start'),
      '$y.${m.toString().padLeft(2, '0')}.${d.toString().padLeft(2, '0')} 首次阅读',
    );
    expect(archivePeriod(t), 4);
    expect(semanticsLabelOf(t, 'stats-archive-total'), '阅读时长，6分52秒');
    expect(
      textOfKey(t, 'stats-date-range'),
      '$y.${m.toString().padLeft(2, '0')}.${d.toString().padLeft(2, '0')} 至今',
    );
    expect(textOfKey(t, 'stats-archive-active-days'), '1天有阅读');

    // All-time is an index of years that actually contain reading only.
    expect(keyOf('stats-archive-all-year-$y'), findsOneWidget);
    expect(keyOf('stats-archive-all-year-${y - 1}'), findsNothing);
    expect(keyOf('stats-archive-all-month-$y-$m'), findsOneWidget);
    expect(
      semanticsLabelOf(t, 'stats-archive-all-month-$y-$m'),
      contains('阅读1天'),
    );
    expect(
      semanticsLabelOf(t, 'stats-archive-all-month-$y-$m'),
      contains('6分52秒'),
    );
    final monthRatio = t.getSize(keyOf('stats-archive-all-months-$y'));
    expect(monthRatio.height / monthRatio.width, closeTo(46 / 320, .001));
    if (m != 1) {
      await tapKey(t, 'stats-archive-all-month-$y-1');
      expect(archivePeriod(t), 4);
    }

    // Removed legacy presentation must not reappear.
    for (final key in [
      'stats-archive-chart-paint',
      'stats-archive-legend-toggle',
      'stats-archive-details-toggle',
      'stats-metric-阅读天数',
      'stats-metric-读完书目',
      'stats-metric-高亮与批注',
      'stats-records-entry',
      'stats-export-annual',
    ]) {
      expect(keyOf(key), findsNothing, reason: key);
    }
    for (final text in [
      '全书进度',
      '阅读日历',
      '时长图例',
      '估算覆盖',
      '最远到达',
      '读完次数',
      '详细阅读数据',
      '阅读天数',
      '阅读日均',
    ]) {
      expect(find.textContaining(text), findsNothing, reason: text);
    }

    // Global progress stays stable across every scope.
    expect(semanticsLabelOf(t, 'stats-progress-current'), contains('82%'));
    expect(textOfKey(t, 'stats-progress-turns'), '累计翻页 82 次');
    final progressRatio = t.getSize(keyOf('stats-progress-matrix'));
    expect(progressRatio.height / progressRatio.width, closeTo(65 / 148, .001));
    await captureFull(t, 'archive-05-all', width: 390);

    await chooseArchive(t, '日');
    expect(archivePeriod(t), 0);
    expect(textOfKey(t, 'stats-date-range'), '$y年$m月$d日');
    expect(
      textOfKey(t, 'stats-archive-weekday-heading'),
      weekdayLabel(f.today),
    );
    expect(semanticsLabelOf(t, 'stats-archive-total'), '阅读时长，6分52秒');
    expect(prefixCount('stats-archive-hour-'), 24);
    final dayRatio = t.getSize(keyOf('stats-archive-matrix'));
    expect(dayRatio.height / dayRatio.width, closeTo(67 / 320, .001));
    expect(textOfKey(t, 'stats-archive-record-label'), '05:00 — 06:00');
    expect(textOfKey(t, 'stats-archive-record-duration'), '4分52秒');
    expect(semanticsLabelOf(t, 'stats-archive-hour-05'), contains('4分52秒'));
    await captureFull(t, 'archive-01-day', width: 390);
    await tapKey(t, 'stats-archive-hour-02');
    expect(textOfKey(t, 'stats-archive-record-label'), '02:00 — 03:00');
    expect(textOfKey(t, 'stats-archive-record-duration'), '2分00秒');
    expect(semanticsLabelOf(t, 'stats-archive-total'), '阅读时长，6分52秒');
    expect(semanticsLabelOf(t, 'stats-progress-current'), contains('82%'));

    await chooseArchive(t, '周');
    expect(archivePeriod(t), 1);
    expect(textOfKey(t, 'stats-date-range'), contains('月'));
    expect(textOfKey(t, 'stats-date-range'), contains('—'));
    expect(prefixCount('stats-archive-day-'), 7);
    final weekRatio = t.getSize(keyOf('stats-archive-matrix'));
    expect(weekRatio.height / weekRatio.width, closeTo(64 / 320, .001));
    expect(
      textOfKey(t, 'stats-archive-record-label'),
      _dayLabel(f.today, f.today),
    );
    expect(
      textOfKey(t, 'stats-archive-record-secondary'),
      weekdayLabel(f.today),
    );
    expect(textOfKey(t, 'stats-archive-record-duration'), '6分52秒');
    await captureFull(t, 'archive-02-week', width: 390);

    await chooseArchive(t, '月');
    expect(archivePeriod(t), 2);
    expect(textOfKey(t, 'stats-date-range'), '$y年$m月');
    expect(textOfKey(t, 'stats-archive-active-days'), '1天有阅读');
    expect(prefixCount('stats-archive-day-'), daysInMonth);
    final monthPaint = t.getSize(keyOf('stats-archive-matrix'));
    expect(
      monthPaint.height / monthPaint.width,
      closeTo(monthMatrixRatio(y, m), .001),
    );
    if (d < daysInMonth) {
      final future = DateTime(y, m, d + 1);
      expect(
        semanticsLabelOf(t, 'stats-archive-day-${keyDay(future)}'),
        contains('未来日期'),
      );
    }
    if (d > 1) {
      final past = DateTime(y, m, d - 1);
      await tapKey(t, 'stats-archive-day-${keyDay(past)}');
      expect(
        textOfKey(t, 'stats-archive-record-label'),
        _dayLabel(past, f.today),
      );
      expect(
        textOfKey(t, 'stats-archive-record-secondary'),
        weekdayLabel(past),
      );
      expect(textOfKey(t, 'stats-archive-record-duration'), '0秒');
      expect(semanticsLabelOf(t, 'stats-archive-total'), '阅读时长，6分52秒');
      expect(semanticsLabelOf(t, 'stats-progress-current'), contains('82%'));
      await tapKey(t, 'stats-archive-day-${keyDay(f.today)}');
    }
    await captureFull(t, 'archive-03-month', width: 390);

    await chooseArchive(t, '年');
    expect(archivePeriod(t), 3);
    expect(textOfKey(t, 'stats-date-range'), '$y年');
    for (var month = 1; month <= 12; month++) {
      expect(
        keyOf('stats-archive-year-month-$y-$month'),
        findsOneWidget,
        reason: '$month月',
      );
    }
    expect(
      semanticsFlag(t, 'stats-archive-year-month-$y-$m', (p) => p.selected),
      isTrue,
    );
    expect(textOfKey(t, 'stats-archive-record-label'), '$m月');
    expect(textOfKey(t, 'stats-archive-record-secondary'), '阅读1天');
    expect(textOfKey(t, 'stats-archive-record-duration'), '6分52秒');
    await captureFull(t, 'archive-04-year', width: 390);
    if (m > 1) {
      await tapKey(t, 'stats-archive-year-month-$y-${m - 1}');
      expect(textOfKey(t, 'stats-archive-record-label'), '${m - 1}月');
      expect(textOfKey(t, 'stats-archive-record-secondary'), '无阅读记录');
      expect(textOfKey(t, 'stats-archive-record-duration'), '0秒');
      await tapKey(t, 'stats-archive-year-month-$y-$m');
    }
    await tapKey(t, 'stats-archive-record-row');
    expect(archivePeriod(t), 2);
    expect(textOfKey(t, 'stats-date-range'), '$y年$m月');
    expect(semanticsLabelOf(t, 'stats-progress-current'), contains('82%'));

    // Low-frequency actions keep navigation, history, collections and export.
    await chooseArchive(t, '年');
    await openMenuAction(t, 'stats-archive-action-export');
    expect(keyOf('stats-export-surface'), findsOneWidget);
    Navigator.of(t.element(keyOf('stats-export-surface'))).pop();
    await t.pumpAndSettle();
    expect(keyOf('stats-archive-page'), findsOneWidget);

    await openMenuAction(t, 'stats-archive-action-records');
    expect(keyOf('stats-records-list'), findsOneWidget);
    expect(find.text('收藏明细'), findsOneWidget);
    Navigator.of(t.element(keyOf('stats-records-list'))).pop();
    await t.pumpAndSettle();
    expect(keyOf('stats-archive-page'), findsOneWidget);

    await openMenuAction(t, 'stats-archive-action-history');
    expect(keyOf('stats-history-page'), findsOneWidget);
    Navigator.of(t.element(keyOf('stats-history-page'))).pop();
    await t.pumpAndSettle();
    expect(keyOf('stats-archive-page'), findsOneWidget);

    await tapKey(t, 'stats-archive-back');
    expect(keyOf('stats-archive-page'), findsNothing);
    handle.dispose();
  });

  testWidgets('archive selections, date picker and record routes stay bound', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    final f = StatsFixture();
    seedMultiDay(f);
    f.attach();
    await showStats(
      t,
      f,
      width: 390,
      height: 2400,
      bookId: f.id(1),
      embedded: false,
      canPop: true,
    );
    final today = f.today;
    final y = f.now.year;
    expect(archivePeriod(t), 4);
    // Only years with real reading exist, newest first.
    expect(keyOf('stats-archive-all-year-$y'), findsOneWidget);
    expect(keyOf('stats-archive-all-year-${y - 1}'), findsOneWidget);
    expect(keyOf('stats-archive-all-year-${y - 2}'), findsNothing);
    expect(semanticsLabelOf(t, 'stats-progress-current'), contains('50%'));
    expect(textOfKey(t, 'stats-progress-turns'), '累计翻页 37 次');

    // Tapping a past year enters year view at its latest active month.
    await tapKey(t, 'stats-archive-all-year-${y - 1}');
    expect(archivePeriod(t), 3);
    expect(textOfKey(t, 'stats-date-range'), '${y - 1}年');
    expect(textOfKey(t, 'stats-archive-record-label'), '6月');
    expect(textOfKey(t, 'stats-archive-record-secondary'), '阅读1天');
    expect(textOfKey(t, 'stats-archive-record-duration'), '1分30秒');
    await tapKey(t, 'stats-archive-record-row');
    expect(archivePeriod(t), 2);
    expect(textOfKey(t, 'stats-date-range'), '${y - 1}年6月');
    expect(textOfKey(t, 'stats-archive-record-label'), '${y - 1}年6月12日');
    expect(
      textOfKey(t, 'stats-archive-record-secondary'),
      weekdayLabel(DateTime(y - 1, 6, 12)),
    );
    expect(textOfKey(t, 'stats-archive-record-duration'), '1分30秒');

    // A reading month in the all-time index drills into that month.
    await chooseArchive(t, '全部');
    await tapKey(t, 'stats-archive-all-month-${y - 1}-6');
    expect(archivePeriod(t), 2);
    expect(textOfKey(t, 'stats-date-range'), '${y - 1}年6月');

    // Month title opens the date picker and cancelling keeps the scope.
    await tapKey(t, 'stats-calendar-picker');
    expect(textOfKey(t, 'stats-year-month-title'), '选择年月');
    await tapKey(t, 'stats-year-month-back');
    expect(keyOf('stats-archive-page'), findsOneWidget);
    expect(archivePeriod(t), 2);
    expect(textOfKey(t, 'stats-date-range'), '${y - 1}年6月');

    // Return to today before checking the current week.
    await openMenuAction(t, 'stats-archive-action-today');
    expect(textOfKey(t, 'stats-date-range'), '${today.year}年${today.month}月');
    final previousMonth = DateTime(today.year, today.month - 1);
    await openMenuAction(t, 'stats-archive-action-prev');
    expect(
      textOfKey(t, 'stats-date-range'),
      '${previousMonth.year}年${previousMonth.month}月',
    );
    await openMenuAction(t, 'stats-archive-action-next');
    expect(textOfKey(t, 'stats-date-range'), '${today.year}年${today.month}月');

    // Week selection updates the compact record without changing scope totals.
    await chooseArchive(t, '周');
    final totalBefore = semanticsLabelOf(t, 'stats-archive-total');
    final weekStart = DateTime(
      today.year,
      today.month,
      today.day - (today.weekday - 1),
    );
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    if (yesterday.isBefore(weekStart)) {
      // Monday: the record row still opens real day details.
      await tapKey(t, 'stats-archive-record-row');
      expect(keyOf('stats-day-page'), findsOneWidget);
      Navigator.of(t.element(keyOf('stats-day-page'))).pop();
      await t.pumpAndSettle();
    } else {
      await tapKey(t, 'stats-archive-day-${keyDay(yesterday)}');
      expect(
        textOfKey(t, 'stats-archive-record-label'),
        _dayLabel(yesterday, today),
      );
      expect(
        textOfKey(t, 'stats-archive-record-secondary'),
        weekdayLabel(yesterday),
      );
      expect(textOfKey(t, 'stats-archive-record-duration'), '1分00秒');
      expect(semanticsLabelOf(t, 'stats-archive-total'), totalBefore);
      expect(semanticsLabelOf(t, 'stats-progress-current'), contains('50%'));
      await tapKey(t, 'stats-archive-record-row');
      expect(keyOf('stats-day-page'), findsOneWidget);
      Navigator.of(t.element(keyOf('stats-day-page'))).pop();
      await t.pumpAndSettle();
    }
    expect(keyOf('stats-archive-page'), findsOneWidget);

    // Future dates stay disabled in month view and never change selection.
    await chooseArchive(t, '月');
    final daysInMonth = DateTime(today.year, today.month + 1, 0).day;
    if (today.day < daysInMonth) {
      final future = DateTime(today.year, today.month, today.day + 1);
      await t.tap(keyOf('stats-archive-day-${keyDay(future)}'));
      await t.pumpAndSettle();
      expect(
        textOfKey(t, 'stats-archive-record-label'),
        _dayLabel(today, today),
      );
    }

    // Year selection updates the record row and the row enters month view.
    await chooseArchive(t, '年');
    await openMenuAction(t, 'stats-archive-action-today');
    expect(textOfKey(t, 'stats-date-range'), '${today.year}年');
    final activeMonth = today.month;
    expect(textOfKey(t, 'stats-archive-record-secondary'), contains('阅读'));
    if (activeMonth > 1) {
      await tapKey(
        t,
        'stats-archive-year-month-${today.year}-${activeMonth - 1}',
      );
      expect(textOfKey(t, 'stats-archive-record-label'), '${activeMonth - 1}月');
      expect(textOfKey(t, 'stats-archive-record-secondary'), '无阅读记录');
    }
    await tapKey(t, 'stats-archive-year-month-${today.year}-$activeMonth');
    await tapKey(t, 'stats-archive-record-row');
    expect(archivePeriod(t), 2);
    expect(textOfKey(t, 'stats-date-range'), '${today.year}年${today.month}月');

    // Day record row opens the real day page with sessions.
    await chooseArchive(t, '日');
    expect(textOfKey(t, 'stats-archive-record-label'), '08:00 — 09:00');
    expect(textOfKey(t, 'stats-archive-record-duration'), '6分52秒');
    await tapKey(t, 'stats-archive-record-row');
    expect(keyOf('stats-day-page'), findsOneWidget);
    Navigator.of(t.element(keyOf('stats-day-page'))).pop();
    await t.pumpAndSettle();
    expect(keyOf('stats-archive-page'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('month matrix adapts to 4 5 and 6 natural weeks', (t) async {
    final f = StatsFixture();
    // February 2021 starts on Monday (4 rows); March 2021 starts on Monday
    // with 31 days (5 rows); May 2021 starts on Saturday (6 rows).
    f.add(1, DateTime(2021, 2, 10, 8), 30 * 60000);
    f.add(1, DateTime(2021, 5, 10, 8), 30 * 60000);
    f.books[f.id(1)]!['title'] = '跨年档案';
    f.attach();
    await showStats(
      t,
      f,
      width: 390,
      height: 2400,
      bookId: f.id(1),
      embedded: false,
      canPop: true,
    );
    await chooseArchive(t, '月');
    expect(archivePeriod(t), 2);
    final now = f.now;

    Future<void> pickMonth(int year, int month) async {
      await tapKey(t, 'stats-calendar-picker');
      final delta = now.year - year;
      if (delta > 0) {
        await t.drag(
          find.byKey(const ValueKey('stats-year-wheel')),
          Offset(0, 48.0 * delta),
        );
        await t.pumpAndSettle();
      }
      expect(
        textOfKey(t, 'stats-year-month-summary'),
        contains('$year年'),
        reason: 'year wheel picked $year',
      );
      await tapKey(t, 'stats-year-month-picker-month-$month');
      await tapKey(t, 'stats-year-month-confirm');
    }

    final nowPaint = t.getSize(keyOf('stats-archive-matrix'));
    expect(
      nowPaint.height / nowPaint.width,
      closeTo(monthMatrixRatio(now.year, now.month), .001),
    );

    await pickMonth(2021, 2);
    expect(textOfKey(t, 'stats-date-range'), '2021年2月');
    expect(prefixCount('stats-archive-day-'), 28);
    final feb = t.getSize(keyOf('stats-archive-matrix'));
    expect(feb.height / feb.width, closeTo(169 / 320, .001));

    await pickMonth(2021, 3);
    expect(textOfKey(t, 'stats-date-range'), '2021年3月');
    expect(prefixCount('stats-archive-day-'), 31);
    final mar = t.getSize(keyOf('stats-archive-matrix'));
    expect(mar.height / mar.width, closeTo(207 / 320, .001));

    await pickMonth(2021, 5);
    expect(textOfKey(t, 'stats-date-range'), '2021年5月');
    expect(prefixCount('stats-archive-day-'), 31);
    final may = t.getSize(keyOf('stats-archive-matrix'));
    expect(may.height / may.width, closeTo(245 / 320, .001));
  });

  testWidgets('progress matrix keeps sub-one-percent position visible', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    final f = StatsFixture();
    f.add(1, DateTime(f.now.year, f.now.month, f.now.day, 9), 61000);
    f.books[f.id(1)]!.addAll(<String, dynamic>{
      'title': '微小进度',
      'author': '测试',
      'length': 2100,
      'pos': 1, // 0.048%, must never round down to 0%
      'turns': 0,
    });
    f.attach();
    await showStats(
      t,
      f,
      width: 390,
      height: 2400,
      bookId: f.id(1),
      embedded: false,
      canPop: true,
    );
    expect(semanticsLabelOf(t, 'stats-archive-total'), '阅读时长，1分01秒');
    expect(semanticsLabelOf(t, 'stats-progress-current'), contains('1%'));
    expect(textOfKey(t, 'stats-progress-turns'), '累计翻页 0 次');
    final ratio = t.getSize(keyOf('stats-progress-matrix'));
    expect(ratio.height / ratio.width, closeTo(65 / 148, .001));
    handle.dispose();
  });

  testWidgets('empty archive shows zero state without fabricating years', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    final f = StatsFixture();
    f.book(1);
    f.books[f.id(1)]!['title'] = '空档案';
    f.attach();
    await showStats(
      t,
      f,
      width: 390,
      height: 2400,
      bookId: f.id(1),
      embedded: false,
      canPop: true,
    );
    expect(archivePeriod(t), 4);
    expect(semanticsLabelOf(t, 'stats-archive-total'), '阅读时长，0秒');
    expect(textOfKey(t, 'stats-archive-book-start'), '尚无阅读记录');
    expect(textOfKey(t, 'stats-archive-active-days'), '0天有阅读');
    expect(keyOf('stats-archive-empty'), findsOneWidget);
    expect(prefixCount('stats-archive-all-year-'), 0);
    expect(semanticsLabelOf(t, 'stats-progress-current'), contains('暂无数据'));
    expect(textOfKey(t, 'stats-progress-turns'), '累计翻页 0 次');
    expect(t.takeException(), isNull);
    await captureFull(t, 'archive-09-empty-all', width: 390);

    await chooseArchive(t, '年');
    expect(archivePeriod(t), 3);
    expect(prefixCount('stats-archive-year-month-'), 12);
    expect(textOfKey(t, 'stats-archive-record-duration'), '0秒');
    expect(t.takeException(), isNull);
    await chooseArchive(t, '月');
    expect(t.takeException(), isNull);
    await chooseArchive(t, '周');
    expect(prefixCount('stats-archive-day-'), 7);
    await chooseArchive(t, '日');
    expect(prefixCount('stats-archive-hour-'), 24);
    expect(t.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('archive adapts to 320dp large text dark and common widths', (
    t,
  ) async {
    final f = StatsFixture();
    seedMultiDay(f);
    f.attach();
    await showStats(
      t,
      f,
      width: 320,
      height: 3600,
      scale: 2,
      brightness: Brightness.dark,
      bookId: f.id(1),
      embedded: false,
      canPop: true,
    );
    expect(archivePeriod(t), 4);
    expect(t.takeException(), isNull, reason: '320 2x all');
    await captureFull(t, 'archive-dark-320-2x-all', width: 320);
    for (final label in ['日', '周', '月', '年']) {
      await chooseArchive(t, label);
      expect(t.takeException(), isNull, reason: '320 2x $label');
      if (label == '月') {
        await captureFull(t, 'archive-dark-320-2x-month', width: 320);
      }
    }
    expect(keyOf('stats-archive-page'), findsOneWidget);
    await disposeStats(t);

    for (final width in [360.0, 412.0]) {
      final fixture = StatsFixture();
      seedArchive(fixture);
      fixture.attach();
      await showStats(
        t,
        fixture,
        width: width,
        height: 2400,
        bookId: fixture.id(1),
        embedded: false,
        canPop: true,
      );
      for (final label in ['全部', '日', '周', '月', '年']) {
        await chooseArchive(t, label);
        expect(keyOf('stats-archive-page'), findsOneWidget);
        expect(t.takeException(), isNull, reason: '${width}dp $label');
      }
      await disposeStats(t);
    }
  });

  testWidgets('archive grid guides capture uses the shared global grid', (
    t,
  ) async {
    final f = StatsFixture();
    seedArchive(f);
    f.attach();
    await showStats(
      t,
      f,
      width: 390,
      height: 2400,
      bookId: f.id(1),
      embedded: false,
      canPop: true,
      gridOverlay: true,
    );
    expect(keyOf('stats-archive-page'), findsOneWidget);
    await captureFull(t, 'archive-10-grid-overlay', width: 390);
  });
}

String _dayLabel(DateTime date, DateTime today) {
  final year = date.year == today.year ? '' : '${date.year}年';
  return '$year${date.month}月${date.day}日';
}
