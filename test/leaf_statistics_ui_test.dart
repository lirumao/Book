import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leaf/main.dart' as app;

import 'support/leaf_stats_fixture.dart';

final periods = keyOf('stats-periods');

Future<void> choose(WidgetTester t, String label) async {
  final page = find.byType(Scrollable).first;
  final state = t.state<ScrollableState>(page);
  state.position.jumpTo(0);
  await t.pumpAndSettle();
  final choice = find.descendant(of: periods, matching: find.text(label));
  await t.tap(choice);
  await t.pumpAndSettle();
}

int? period(WidgetTester t) {
  final target = t.widget(periods);
  if (target is CupertinoSlidingSegmentedControl<int>) return target.groupValue;
  for (final (i, key) in const [
    (0, 'stats-period-0'),
    (1, 'stats-period-1'),
    (2, 'stats-period-2'),
    (3, 'stats-period-3'),
    (4, 'stats-period-4'),
  ]) {
    final label = find.descendant(
      of: keyOf(key),
      matching: find.byType(AnimatedDefaultTextStyle),
    );
    if (label.evaluate().isEmpty) continue;
    final style = t.widget<AnimatedDefaultTextStyle>(label.first).style;
    if (style.fontWeight == FontWeight.w600) return i;
  }
  for (var i = 0; i < 5; i++) {
    final finder = keyOf('stats-archive-period-$i');
    if (finder.evaluate().isEmpty) continue;
    if (t.widget<Semantics>(finder).properties.selected == true) return i;
  }
  return null;
}

String textOf(WidgetTester t, String key) {
  final widget = t.widget(keyOf(key));
  if (widget is Text) {
    return widget.data ?? widget.textSpan?.toPlainText() ?? '';
  }
  throw StateError('$key is not a Text widget');
}

Future<void> back(WidgetTester t, String key) async {
  Navigator.of(t.element(keyOf(key))).pop();
  await t.pumpAndSettle();
}

Future<void> evidence(WidgetTester t, String filename) async {
  final target = Platform.environment['LEAF_STATS_CAPTURE_DIR'];
  if (target == null || target.isEmpty) return;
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

DateTime weekStart(DateTime d) =>
    DateTime(d.year, d.month, d.day - (d.weekday - 1));

String weekDateLabel(DateTime today) {
  final a = weekStart(today);
  final b = DateTime(a.year, a.month, a.day + 6);
  final withYear = a.year != today.year || b.year != a.year;
  final head = withYear
      ? '${a.year}年${a.month}月${a.day}日'
      : '${a.month}月${a.day}日';
  final tail = withYear && b.year != a.year
      ? '${b.year}年${b.month}月${b.day}日'
      : a.month == b.month
      ? '${b.day}日'
      : '${b.month}月${b.day}日';
  return '$head \u2014 $tail';
}

void seedSyntheticWeek(StatsFixture f) {
  final mon = weekStart(f.today);
  void add(int book, int day, int hour, int minutes) {
    f.add(
      book,
      DateTime(mon.year, mon.month, mon.day + day, hour),
      minutes * 60000,
    );
  }

  // [32, 0, 24, 41, 18, 23, 0] minutes; 3 books [67, 43, 28] minutes.
  add(1, 0, 8, 32);
  add(2, 2, 8, 24);
  add(1, 3, 8, 35);
  add(2, 3, 9, 6);
  add(2, 4, 8, 13);
  add(3, 4, 9, 5);
  add(3, 5, 8, 23);
  f.books[f.id(1)]!['title'] = '置身事内';
  f.books[f.id(2)]!['title'] = '可能性的艺术';
  f.books[f.id(3)]!['title'] = '献给阿尔吉侬的花束';
}

Future<void> tapBar(WidgetTester t, int index, int count) async {
  await revealKey(t, 'stats-histogram-hit-zone');
  final rect = t.getRect(keyOf('stats-histogram-hit-zone'));
  await t.tapAt(
    Offset(rect.left + (index + .5) / count * rect.width, rect.center.dy),
  );
  await t.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('overview defaults to all-time and week reconciles days, books', (
    t,
  ) async {
    final f = StatsFixture();
    seedSyntheticWeek(f);
    f.attach();
    await showStats(t, f, width: 360, height: 740);

    expect(period(t), 4);
    expect(find.text('统计'), findsOneWidget);
    expect(keyOf('stats-title'), findsOneWidget);
    expect(find.text('阅读时长'), findsOneWidget);
    expect(
      t
          .getRect(
            find.descendant(
              of: keyOf('stats-period-0'),
              matching: find.text('每日'),
            ),
          )
          .center
          .dy,
      closeTo(t.getRect(find.text('阅读时长')).center.dy, .5),
    );
    for (final label in ['每日', '每周', '每月', '每年', '总计']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('日'), findsNothing);
    expect(find.text('周'), findsNothing);
    expect(find.text('月'), findsNothing);
    expect(find.text('本周阅读'), findsNothing);
    expect(find.text('2 小时 18 分钟'), findsOneWidget);
    expect(find.text('5 天有阅读'), findsOneWidget);
    expect(find.text('读过的书'), findsOneWidget);
    expect(find.text('3 本'), findsOneWidget);
    expect(find.text('读得最久 · 《置身事内》'), findsNothing);
    expect(keyOf('stats-books-entry'), findsNothing);
    expect(textOf(t, 'stats-date-range'), '全部时间');
    expect(keyOf('stats-prev-period'), findsNothing);
    expect(keyOf('stats-next-period'), findsNothing);
    for (final removed in [
      '阅读日日均',
      '读完书目',
      '高亮与批注',
      '个人记录',
      '阅读排行',
      '阅读日历',
      '导出年度阅读档案',
      '更多指标',
    ]) {
      expect(find.text(removed), findsNothing, reason: removed);
    }
    await evidence(t, '09-default-all');

    await choose(t, '每周');
    expect(period(t), 1);
    expect(textOf(t, 'stats-date-range'), weekDateLabel(f.today));
    expect(find.text('2 小时 18 分钟'), findsOneWidget);
    expect(find.text('5 天有阅读'), findsOneWidget);
    expect(find.text('读过的书'), findsOneWidget);
    expect(find.text('3 本'), findsOneWidget);
    await evidence(t, '10-default-week');

    final booksTop = t.getTopLeft(keyOf('stats-books-section')).dy;
    Future<void> toTop() async {
      final page = t.state<ScrollableState>(find.byType(Scrollable).first);
      page.position.jumpTo(0);
      await t.pumpAndSettle();
    }

    // 周视图只允许选择不晚于今天的日期；周一运行时不能固定点周四。
    final selectedBar = math.min(3, f.today.weekday - 1);
    const weekMinutes = [32, 0, 24, 41, 18, 23, 0];
    final selectedLabel =
        '周${'一二三四五六日'[selectedBar]} · ${weekMinutes[selectedBar]} 分钟';
    await tapBar(t, selectedBar, 7);
    await toTop();
    expect(find.text(selectedLabel), findsOneWidget);
    expect(find.text('当天记录'), findsOneWidget);
    expect(keyOf('stats-day-page'), findsNothing);
    expect(
      t.getTopLeft(keyOf('stats-books-section')).dy,
      closeTo(booksTop, .01),
    );
    await evidence(t, '11-selected-week');

    await tapBar(t, selectedBar, 7);
    await toTop();
    expect(find.text('5 天有阅读'), findsOneWidget);
    expect(find.text('当天记录'), findsNothing);
    expect(
      t.getTopLeft(keyOf('stats-books-section')).dy,
      closeTo(booksTop, .01),
    );

    await tapBar(t, selectedBar, 7);
    await tapKey(t, 'stats-day-record');
    expect(keyOf('stats-day-page'), findsOneWidget);
    expect(keyOf('stats-view-day'), findsNothing);
    expect(find.text('查看当日统计'), findsNothing);
    expect(find.text('详细记录'), findsNothing);
    final selectedDay = DateTime(
      weekStart(f.today).year,
      weekStart(f.today).month,
      weekStart(f.today).day + selectedBar,
    );
    expect(
      textOf(t, 'stats-day-date'),
      '${selectedDay.year.toString().padLeft(4, '0')}.'
      '${selectedDay.month.toString().padLeft(2, '0')}.'
      '${selectedDay.day.toString().padLeft(2, '0')}',
    );
    expect(
      textOf(t, 'stats-day-weekday'),
      '星期${'一二三四五六日'[selectedDay.weekday - 1]}',
    );
    await back(t, 'stats-day-page');
    expect(keyOf('stats-overview-page'), findsOneWidget);
    await toTop();
    expect(period(t), 1);
    await disposeStats(t);
  });

  testWidgets('overview book grid opens each book archive directly', (t) async {
    final f = StatsFixture();
    seedSyntheticWeek(f);
    f.attach();
    await showStats(t, f, width: 360, height: 740);
    await choose(t, '每周');
    expect(period(t), 1);

    expect(keyOf('stats-books-entry'), findsNothing);
    for (final id in [1, 2, 3]) {
      expect(keyOf('stats-overview-book-${f.id(id)}'), findsOneWidget);
    }
    expect(find.textContaining('榜首'), findsNothing);
    expect(find.textContaining('第 1 名'), findsNothing);
    expect(find.text('线长表示与本期榜首的时长之比'), findsNothing);
    expect(find.text('日'), findsNothing);
    expect(find.text('周'), findsNothing);
    expect(find.text('月'), findsNothing);

    await tapKey(t, 'stats-overview-book-${f.id(1)}');
    expect(find.text('阅读档案'), findsOneWidget);
    expect(find.text('当前阅读位置'), findsOneWidget);
    expect(period(t), 4);
    await disposeStats(t);
  });

  testWidgets('year and all-time tabs aggregate the same SQLite history', (
    t,
  ) async {
    final f = StatsFixture();
    final now = f.now;
    final todaySlot = DateTime(now.year, now.month, now.day, 8);
    f.add(1, todaySlot, 60 * 60000);
    f.add(2, todaySlot.add(const Duration(minutes: 10)), 30 * 60000);
    final prevYear = now.year - 1;
    f.add(1, DateTime(prevYear, 6, 1, 9), 40 * 60000);
    f.add(3, DateTime(prevYear, 6, 2, 9), 20 * 60000);
    f.books[f.id(1)]!['title'] = '置身事内';
    f.books[f.id(2)]!['title'] = '可能性的艺术';
    f.books[f.id(3)]!['title'] = '献给阿尔吉侬的花束';
    f.attach();
    await showStats(t, f, width: 360, height: 740);

    expect(period(t), 4);
    expect(keyOf('stats-year-heatmap'), findsNothing);
    expect(textOf(t, 'stats-date-range'), '全部时间');
    expect(find.text('2 小时 30 分钟'), findsOneWidget);
    expect(find.text('3 天有阅读'), findsOneWidget);
    expect(find.text('3 本'), findsOneWidget);
    for (final id in [1, 2, 3]) {
      expect(keyOf('stats-overview-book-${f.id(id)}'), findsOneWidget);
    }
    final totalMonths = now.month + 7;
    await tapBar(t, totalMonths - 1, totalMonths);
    expect(
      find.text('${now.year}年${now.month}月 · 1 小时 30 分钟'),
      findsOneWidget,
    );
    expect(find.text('当天记录'), findsNothing);
    await evidence(t, '16-all-time');

    await choose(t, '每年');
    expect(period(t), 3);
    expect(textOf(t, 'stats-date-range'), '${now.year}年');
    expect(find.text('1 小时 30 分钟'), findsOneWidget);
    expect(find.text('2 本'), findsOneWidget);
    expect(keyOf('stats-year-heatmap'), findsOneWidget);
    expect(
      find.descendant(
        of: keyOf('stats-year-heatmap'),
        matching: find.text('少'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: keyOf('stats-year-heatmap'),
        matching: find.text('多'),
      ),
      findsOneWidget,
    );
    expect(keyOf('stats-overview-book-${f.id(1)}'), findsOneWidget);
    expect(keyOf('stats-overview-book-${f.id(2)}'), findsOneWidget);
    expect(keyOf('stats-overview-book-${f.id(3)}'), findsNothing);
    expect(keyOf('stats-prev-period'), findsOneWidget);
    expect(keyOf('stats-next-period'), findsOneWidget);
    await evidence(t, '17-year-heatmap');
    await tapBar(t, now.month - 1, 12);
    expect(
      find.text('${now.month}月 · 1 小时 30 分钟'),
      findsOneWidget,
    );
    expect(find.text('当天记录'), findsNothing);

    final statsScroll = t.state<ScrollableState>(find.byType(Scrollable).first);
    statsScroll.position.jumpTo(0);
    await t.pumpAndSettle();
    await t.tap(keyOf('stats-date-button'));
    await t.pumpAndSettle();
    expect(find.text('选择年份'), findsOneWidget);
    expect(keyOf('stats-year-wheel'), findsOneWidget);
    expect(keyOf('stats-year-month-picker-month-1'), findsNothing);
    await t.drag(keyOf('stats-year-wheel'), const Offset(0, 60));
    await t.pumpAndSettle();
    await t.tap(keyOf('stats-year-month-confirm'));
    await t.pumpAndSettle();
    t
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .jumpTo(0);
    await t.pumpAndSettle();
    expect(period(t), 3);
    expect(textOf(t, 'stats-date-range'), '$prevYear年');
    expect(find.text('1 小时'), findsOneWidget);
    expect(find.text('2 本'), findsOneWidget);
    expect(keyOf('stats-overview-book-${f.id(1)}'), findsOneWidget);
    expect(keyOf('stats-overview-book-${f.id(2)}'), findsNothing);
    expect(keyOf('stats-overview-book-${f.id(3)}'), findsOneWidget);

    await tapKey(t, 'stats-next-period');
    expect(textOf(t, 'stats-date-range'), '${now.year}年');
    expect(find.text('1 小时 30 分钟'), findsOneWidget);

    await choose(t, '总计');
    expect(period(t), 4);
    expect(textOf(t, 'stats-date-range'), '全部时间');
    expect(find.text('2 小时 30 分钟'), findsOneWidget);
    expect(find.text('3 本'), findsOneWidget);
    expect(keyOf('stats-year-heatmap'), findsNothing);
    await disposeStats(t);
  });

  testWidgets('overview keeps annual export and goals; no long-term page', (
    t,
  ) async {
    final f = StatsFixture();
    seedSyntheticWeek(f);
    f.add(1, DateTime(f.now.year - 1, 6, 1, 9), 1800000);
    f.attach();
    await showStats(t, f, width: 360, height: 740);

    expect(period(t), 4);
    expect(keyOf('stats-daily-goal'), findsOneWidget);
    expect(keyOf('stats-annual-goal'), findsOneWidget);
    expect(
      t.getTopLeft(keyOf('stats-goals')).dy,
      lessThan(t.getTopLeft(keyOf('stats-books-section')).dy),
    );
    expect(keyOf('stats-export-annual'), findsNothing);
    expect(find.text('长期回顾'), findsNothing);
    expect(keyOf('stats-longterm-page'), findsNothing);

    await tapKey(t, 'stats-history-entry');
    expect(keyOf('stats-history-page'), findsOneWidget);
    for (final legacy in ['长期回顾', '全部图书', '年份', '月份', '定位日期', '清除筛选']) {
      expect(find.text(legacy), findsNothing, reason: legacy);
    }
    await t.tap(keyOf('stats-history-filter'));
    await t.pumpAndSettle();
    expect(find.text('筛选记录'), findsOneWidget);
    expect(find.text('长期回顾'), findsNothing);
    expect(keyOf('stats-longterm-entry'), findsNothing);
    await t.tapAt(const Offset(30, 30));
    await t.pumpAndSettle();
    await t.tap(keyOf('stats-history-back'));
    await t.pumpAndSettle();

    await choose(t, '每年');
    expect(period(t), 3);
    expect(keyOf('stats-export-annual'), findsOneWidget);
    await choose(t, '总计');
    expect(period(t), 4);
    expect(keyOf('stats-export-annual'), findsNothing);
    await disposeStats(t);
  });

  testWidgets('reading goals edit real settings and roll back on failure', (
    t,
  ) async {
    final f = StatsFixture();
    f.add(1, DateTime(f.now.year, f.now.month, f.now.day, 9), 120600);
    f.attach();
    await showStats(t, f);

    Future<void> setGoal(
      String v, {
      String option = '每日阅读分钟数',
    }) async {
      await tapKey(t, 'stats-goals-edit');
      await t.tap(find.text(option));
      await t.pumpAndSettle();
      await t.enterText(find.byType(CupertinoTextField), v);
      await t.tap(find.text('完成'));
      await t.pumpAndSettle();
    }

    await setGoal('1');
    expect(app.settings['daily'], 1);
    expect(find.textContaining('/ 1 分钟'), findsOneWidget);
    expect(textOf(t, 'stats-daily-remaining'), '今日目标已达成');
    await setGoal('0');
    expect(app.settings['daily'], 0);
    expect(textOf(t, 'stats-daily-target'), '/ 未设置');
    await setGoal('10');
    expect(app.settings['daily'], 10);
    expect(find.textContaining('/ 10 分钟'), findsOneWidget);
    final old = app.root;
    app.root = '$old/nonexistent/path';
    try {
      await setGoal('15');
      expect(find.textContaining('目标未保存'), findsOneWidget);
      expect(app.settings['daily'], 10);
      await t.tap(find.text('好'));
      await t.pumpAndSettle();
    } finally {
      app.root = old;
    }
    await disposeStats(t);
  });

  testWidgets('goal module reuses live history and finished book counts', (
    t,
  ) async {
    final f = StatsFixture();
    f.add(
      1,
      DateTime(f.now.year, f.now.month, f.now.day, 8),
      8 * 60000 + 52000,
    );
    f.book(2);
    f.books[f.id(2)]!['finishes'] = [keyDay(f.today)];
    f.attach();
    app.settings['daily'] = 30;
    app.settings['annual'] = 10;
    await showStats(t, f, width: 390, height: 844);

    expect(find.text('阅读目标'), findsOneWidget);
    expect(find.text('调整目标'), findsOneWidget);
    expect(find.text('每日阅读'), findsOneWidget);
    expect(find.text('01 / DAILY'), findsOneWidget);
    expect(textOf(t, 'stats-daily-duration'), '08:52');
    expect(textOf(t, 'stats-daily-target'), '/ 30 分钟');
    expect(textOf(t, 'stats-daily-percent'), '29%');
    expect(textOf(t, 'stats-daily-total'), '今日累计');
    expect(textOf(t, 'stats-daily-remaining'), '还差21分8秒');
    expect(find.text('年度读完'), findsOneWidget);
    expect(find.text('02 / YEARLY'), findsOneWidget);
    expect(textOf(t, 'stats-annual-finished'), '1');
    expect(textOf(t, 'stats-annual-target'), '/ 10 本');
    expect(textOf(t, 'stats-annual-progress'), '${f.now.year}年度进度');
    expect(textOf(t, 'stats-annual-percent'), '10%');
    expect(
      t.getTopLeft(keyOf('stats-goals')).dy,
      lessThan(t.getTopLeft(keyOf('stats-books-section')).dy),
    );

    await tapKey(t, 'stats-goals-edit');
    await t.tap(find.text('年度读完本数'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(CupertinoTextField), '20');
    await t.tap(find.text('完成'));
    await t.pumpAndSettle();
    expect(app.settings['annual'], 20);
    expect(textOf(t, 'stats-annual-target'), '/ 20 本');
    expect(textOf(t, 'stats-annual-percent'), '5%');
    await disposeStats(t);
  });

  testWidgets(
    'annual export is bounded, carries a real year view, and saves a full PNG',
    (t) async {
      final f = StatsFixture()
        ..seed(count: 17)
        ..attach();
      await showStats(t, f, width: 390, height: 640);
      await choose(t, '每年');
      expect(period(t), 3);
      await tapKey(t, 'stats-export-annual');
      final area = keyOf('stats-export-surface');
      expect(area, findsOneWidget);
      expect(
        find.descendant(of: area, matching: find.textContaining('12 月　')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: area, matching: find.text('每月阅读')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: area, matching: find.byType(Image)),
        findsNWidgets(16),
      );
      expect(
        find.descendant(of: area, matching: keyOf('stats-annual-save')),
        findsNothing,
      );
      final size = t.getSize(area);
      expect(size.height, greaterThan(640));
      await t.tap(keyOf('stats-annual-save'));
      for (int i = 0; i < 300 && f.saved == null; i++) {
        await t.pump(const Duration(milliseconds: 16));
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
      }
      final bytes = f.saved?['bytes'] as Uint8List?;
      expect(bytes, isNotNull);
      expect(bytes!.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
      final hdr = ByteData.sublistView(bytes);
      final ratio = math.min(2.0, 4096 / math.max(size.width, size.height));
      final target = Platform.environment['LEAF_STATS_CAPTURE_DIR'];
      if (target != null && target.isNotEmpty) {
        Directory(target).createSync(recursive: true);
        File('$target/03-annual-real-export.png').writeAsBytesSync(bytes);
      }
      expect(hdr.getUint32(16), closeTo(size.width * ratio, 1));
      expect(hdr.getUint32(20), closeTo(size.height * ratio, 1));
      expect(f.saved!['name'], contains('${f.now.year}'));
      expect(f.saved!['type'], 'image/png');
      await disposeStats(t);
    },
  );

  testWidgets('empty state keeps navigation and never renders zero bars', (
    t,
  ) async {
    final f = StatsFixture();
    f.book(1); // Metadata exists, but there is no valid timed duration.
    f.attach();
    await showStats(
      t,
      f,
      width: 320,
      height: 640,
      scale: 2,
      brightness: Brightness.dark,
    );
    expect(period(t), 4);
    expect(find.text('暂无计时时长'), findsOneWidget);
    expect(keyOf('stats-overview-chart'), findsNothing);
    expect(find.text('读过的书'), findsOneWidget);
    expect(find.text('0 本'), findsOneWidget);
    expect(find.text('这段时间还没有读过的书'), findsOneWidget);
    expect(keyOf('stats-history-entry'), findsOneWidget);
    expect(find.text('全部时间'), findsOneWidget);
    expect(keyOf('stats-date-range'), findsOneWidget);
    expect(t.takeException(), isNull);
    for (final (label, p) in const [
      ('每日', 0),
      ('每周', 1),
      ('每月', 2),
      ('每年', 3),
      ('总计', 4),
      ('每周', 1),
    ]) {
      await choose(t, label);
      expect(period(t), p);
      expect(find.text('暂无计时时长'), findsOneWidget);
      expect(find.text('1 天有阅读'), findsNothing);
      expect(find.text('0 本'), findsOneWidget);
      expect(t.takeException(), isNull);
    }
    await choose(t, '每年');
    expect(keyOf('stats-year-heatmap'), findsNothing);
    await t.tap(keyOf('stats-history-entry'));
    await t.pumpAndSettle();
    expect(keyOf('stats-history-page'), findsOneWidget);
    expect(find.text('没有符合条件的阅读记录'), findsOneWidget);
    await t.tap(keyOf('stats-history-filter'));
    await t.pumpAndSettle();
    expect(find.text('筛选记录'), findsOneWidget);
    expect(find.text('查看阅读记录'), findsOneWidget);
    expect(find.text('长期回顾'), findsNothing);
    expect(keyOf('stats-history-filter-apply'), findsOneWidget);
    expect(keyOf('stats-history-filter-reset'), findsOneWidget);
    await disposeStats(t);
  });

  testWidgets('missing metadata and empty titles stay in the book list', (
    t,
  ) async {
    final f = StatsFixture();
    final at = DateTime(f.now.year, f.now.month, f.now.day, 8);
    f.add(1, at, 20 * 60000);
    f.add(2, at.add(const Duration(minutes: 5)), 10 * 60000);
    f.add(3, at.add(const Duration(minutes: 10)), 5 * 60000);
    f.books[f.id(1)]!['title'] = '同名书';
    f.books[f.id(2)]!['title'] = '同名书';
    f.books[f.id(3)]!['title'] = '';
    f.attach();
    await showStats(t, f, width: 360, height: 740);
    expect(find.text('35 分钟'), findsOneWidget);
    expect(find.text('3 本'), findsOneWidget);
    expect(find.textContaining('读得最久'), findsNothing);
    for (final id in [1, 2, 3]) {
      expect(keyOf('stats-overview-book-${f.id(id)}'), findsOneWidget);
    }
    expect(find.text('未命名图书'), findsWidgets);
    expect(find.text('20 分钟'), findsNothing);
    await tapKey(t, 'stats-overview-book-${f.id(3)}');
    expect(find.text('阅读档案'), findsOneWidget);
    expect(find.text('未命名图书'), findsWidgets);
    await disposeStats(t);
  });

  testWidgets('missing metadata keeps a disabled placeholder in the grid', (
    t,
  ) async {
    final f = StatsFixture();
    final at = DateTime(f.now.year, f.now.month, f.now.day, 8);
    f.add(1, at, 20 * 60000);
    f.add(2, at.add(const Duration(minutes: 5)), 40 * 60000);
    f.books[f.id(1)]!['title'] = '仍有书名';
    f.books.remove(f.id(2));
    f.attach();
    await showStats(t, f, width: 360, height: 740);
    expect(find.text('2 本'), findsOneWidget);
    expect(find.textContaining('读得最久'), findsNothing);
    expect(keyOf('stats-overview-book-${f.id(2)}'), findsOneWidget);
    expect(find.text('已移除的书籍'), findsOneWidget);
    await tapKey(t, 'stats-overview-book-${f.id(2)}');
    expect(keyOf('stats-overview-page'), findsOneWidget);
    expect(find.text('阅读档案'), findsNothing);
    await tapKey(t, 'stats-overview-book-${f.id(1)}');
    expect(find.text('阅读档案'), findsOneWidget);
    expect(find.text('仍有书名'), findsWidgets);
    await disposeStats(t);
  });

  testWidgets('day uses 24 hour buckets and month keeps every date bucket', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    final f = StatsFixture();
    final now = f.now;
    f.add(1, DateTime(now.year, now.month, now.day, now.hour, 5), 23 * 60000);
    f.attach();
    await showStats(t, f, width: 360, height: 740);

    await choose(t, '每日');
    expect(period(t), 0);
    expect(find.text('今日阅读'), findsNothing);
    expect(
      textOf(t, 'stats-date-range'),
      '${now.month}月${now.day}日\u3000星期${'一二三四五六日'[now.weekday - 1]}',
    );
    expect(find.text('按小时'), findsOneWidget);
    expect(find.text('1 天有阅读'), findsNothing);
    await evidence(t, '15-daily');
    final hour = now.hour;
    await tapBar(t, hour, 24);
    final start = hour.toString().padLeft(2, '0');
    final end = (hour + 1).toString().padLeft(2, '0');
    expect(find.text('$start:00–$end:00 · 23 分钟'), findsOneWidget);
    expect(find.text('当天记录'), findsNothing);
    if (hour < 23) {
      await tapBar(t, hour + 1, 24);
      expect(find.text('$start:00–$end:00 · 23 分钟'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('未来小时')), findsWidgets);
    }

    await choose(t, '每月');
    expect(period(t), 2);
    expect(find.text('本月阅读'), findsNothing);
    expect(textOf(t, 'stats-date-range'), '${now.year}年${now.month}月');
    expect(find.text('1 天有阅读'), findsOneWidget);
    final days = DateTime(now.year, now.month + 1, 0).day;
    if (now.day > 1) {
      await tapBar(t, 0, days);
      expect(find.text('1日 · 无时长记录'), findsOneWidget);
      expect(find.text('当天记录'), findsOneWidget);
    }
    await tapBar(t, now.day - 1, days);
    expect(find.text('${now.day}日 · 23 分钟'), findsOneWidget);
    if (days > now.day) {
      await tapBar(t, days - 1, days);
      expect(find.text('${now.day}日 · 23 分钟'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('未来日期')), findsWidgets);
    }
    handle.dispose();
    await disposeStats(t);
  });

  testWidgets('date text opens picker and spells the year across years', (
    t,
  ) async {
    final f = StatsFixture();
    f.add(1, DateTime(f.now.year, f.now.month, f.now.day, 9), 60000);
    f.add(1, DateTime(f.now.year - 1, 6, 1, 9), 60000);
    f.attach();
    await showStats(t, f, width: 360, height: 740);

    await choose(t, '每日');
    expect(
      textOf(t, 'stats-date-range'),
      '${f.now.month}月${f.now.day}日\u3000星期${'一二三四五六日'[f.now.weekday - 1]}',
    );
    await t.tap(keyOf('stats-date-button'));
    await t.pumpAndSettle();
    expect(find.text('选择日期'), findsOneWidget);
    expect(keyOf('stats-date-info'), findsOneWidget);
    await t.tap(keyOf('stats-date-month-toggle'));
    await t.pumpAndSettle();
    expect(find.text('选择年月'), findsOneWidget);
    expect(keyOf('stats-year-wheel'), findsOneWidget);
    expect(keyOf('stats-year-month-picker-month-1'), findsOneWidget);
    await t.drag(keyOf('stats-year-wheel'), const Offset(0, 60));
    await t.pumpAndSettle();
    await t.tap(keyOf('stats-year-month-confirm'));
    await t.pumpAndSettle();
    expect(find.text('选择日期'), findsOneWidget);
    expect(
      textOf(t, 'stats-date-info'),
      startsWith('${f.now.year - 1}年'),
    );
    await t.tap(keyOf('stats-date-confirm'));
    await t.pumpAndSettle();
    final label = textOf(t, 'stats-date-range');
    expect(label, startsWith('${f.now.year - 1}年'));
    expect(label, contains('星期'));
    await disposeStats(t);
  });

  testWidgets('320dp at 200 percent type wraps without losing entries', (
    t,
  ) async {
    final f = StatsFixture();
    seedSyntheticWeek(f);
    f.attach();
    await showStats(t, f, width: 320, height: 640, scale: 2);
    expect(period(t), 4);
    await choose(t, '每周');
    expect(period(t), 1);
    expect(find.text('2 小时 18 分钟'), findsOneWidget);
    expect(keyOf('stats-history-entry'), findsOneWidget);
    expect(t.takeException(), isNull);
    final selectedBar = math.min(3, f.today.weekday - 1);
    const weekMinutes = [32, 0, 24, 41, 18, 23, 0];
    await tapBar(t, selectedBar, 7);
    expect(
      find.text(
        '周${'一二三四五六日'[selectedBar]} · ${weekMinutes[selectedBar]} 分钟',
      ),
      findsOneWidget,
    );
    expect(find.text('当天记录'), findsOneWidget);
    await revealKey(t, 'stats-books-section');
    expect(find.text('读过的书'), findsOneWidget);
    expect(t.takeException(), isNull);
    await choose(t, '每年');
    expect(period(t), 3);
    expect(keyOf('stats-year-heatmap'), findsOneWidget);
    expect(t.takeException(), isNull);
    await disposeStats(t);
  });

  testWidgets('history diary groups months, shows covers, and filters in sheet', (
    t,
  ) async {
    final f = StatsFixture();
    final now = f.now;
    final todaySlot = DateTime(now.year, now.month, now.day, 8);
    f.add(1, todaySlot, 90000);
    f.add(2, todaySlot.add(const Duration(minutes: 10)), 30000);
    final prevMonthDay = DateTime(now.year, now.month - 1, 15, 9);
    f.add(1, prevMonthDay, 45000);
    final prevYearDay = DateTime(now.year - 1, 6, 1, 9);
    f.add(2, prevYearDay, 60000);
    f.books[f.id(1)]!['title'] = '置身事内';
    f.books[f.id(2)]!['title'] = '可能性的艺术';
    f.attach();
    await showStats(t, f, width: 360, height: 740);

    await tapKey(t, 'stats-history-entry');
    expect(keyOf('stats-history-page'), findsOneWidget);
    expect(find.text('阅读历史'), findsOneWidget);
    expect(keyOf('stats-history-title'), findsOneWidget);
    expect(keyOf('stats-history-back'), findsOneWidget);
    expect(keyOf('stats-history-calendar'), findsOneWidget);
    expect(keyOf('stats-history-filter'), findsOneWidget);
    for (final legacy in ['长期回顾', '全部图书', '年份', '月份', '定位日期', '清除筛选']) {
      expect(find.text(legacy), findsNothing, reason: legacy);
    }

    final todayKey = keyDay(f.today);
    final prevMonthKey = keyDay(prevMonthDay);
    final prevYearKey = keyDay(prevYearDay);
    expect(
      keyOf('stats-history-month-${todayKey.substring(0, 7)}'),
      findsOneWidget,
    );
    expect(
      keyOf('stats-history-month-${prevMonthKey.substring(0, 7)}'),
      findsOneWidget,
    );
    expect(
      keyOf('stats-history-month-${prevYearKey.substring(0, 7)}'),
      findsOneWidget,
    );
    final dayEntry = keyOf('stats-history-entry-$todayKey');
    expect(dayEntry, findsOneWidget);
    expect(
      find.descendant(of: dayEntry, matching: find.text('${f.today.day}')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: dayEntry,
        matching: find.text('星期${'一二三四五六日'[now.weekday - 1]}'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dayEntry, matching: find.text('2 分钟')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dayEntry, matching: find.text('2 本书')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dayEntry, matching: find.text('1 分钟 30 秒')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dayEntry, matching: find.text('30 秒')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dayEntry, matching: find.text('置身事内')),
      findsWidgets,
    );
    expect(
      find.descendant(of: dayEntry, matching: find.text('可能性的艺术')),
      findsWidgets,
    );
    expect(
      find.descendant(of: dayEntry, matching: find.byType(Image)),
      findsNWidgets(2),
    );
    await evidence(t, '20-history-diary');

    await t.tap(keyOf('stats-history-date-$todayKey'));
    await t.pumpAndSettle();
    expect(keyOf('stats-day-page'), findsOneWidget);
    Navigator.of(t.element(keyOf('stats-day-page'))).pop();
    await t.pumpAndSettle();
    expect(keyOf('stats-history-page'), findsOneWidget);

    await t.tap(keyOf('stats-history-calendar'));
    await t.pumpAndSettle();
    expect(find.text('选择日期'), findsOneWidget);
    expect(keyOf('stats-date-confirm'), findsOneWidget);
    expect(keyOf('stats-date-info'), findsOneWidget);
    expect(keyOf('stats-date-record-$todayKey'), findsOneWidget);
    await t.tap(keyOf('stats-date-cancel'));
    await t.pumpAndSettle();
    expect(keyOf('stats-history-page'), findsOneWidget);

    Future<void> scrub(String key, double dx) async {
      await t.timedDrag(
        keyOf(key),
        Offset(dx, 0),
        const Duration(milliseconds: 900),
      );
      await t.pumpAndSettle();
    }

    await t.tap(keyOf('stats-history-filter'));
    await t.pumpAndSettle();
    expect(find.text('筛选记录'), findsOneWidget);
    for (final label in ['时间范围', '图书范围', '查看阅读记录']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('长期回顾'), findsNothing);
    expect(textOf(t, 'stats-history-filter-book-name'), '全部图书');
    expect(keyOf('stats-history-filter-year-rail'), findsNothing);
    expect(keyOf('stats-history-filter-book-rail'), findsOneWidget);
    expect(keyOf('stats-history-filter-reset'), findsOneWidget);
    expect(keyOf('stats-history-filter-apply'), findsOneWidget);
    await t.tap(keyOf('stats-history-filter-mode-month'));
    await t.pumpAndSettle();
    expect(keyOf('stats-history-filter-year-rail'), findsOneWidget);
    expect(keyOf('stats-history-filter-month-rail'), findsOneWidget);
    await evidence(t, '21-history-filter');

    // Year mode occupies the full width with a single rail; both wrap
    // directions cycle over the real history years (now-2 .. now).
    await t.tap(keyOf('stats-history-filter-mode-year'));
    await t.pumpAndSettle();
    expect(keyOf('stats-history-filter-month-rail'), findsNothing);
    expect(textOf(t, 'stats-history-filter-start-value'), '${now.year - 2}年');
    expect(textOf(t, 'stats-history-filter-end-value'), '${now.year}年');
    expect(textOf(t, 'stats-history-filter-summary'), '共 3 年');
    await scrub('stats-history-filter-year-rail', 22);
    expect(textOf(t, 'stats-history-filter-start-value'), '${now.year}年');
    await scrub('stats-history-filter-year-rail', -22);
    expect(textOf(t, 'stats-history-filter-start-value'), '${now.year - 2}年');
    // Narrow to the single previous year.
    await t.tap(keyOf('stats-history-filter-end'));
    await t.pumpAndSettle();
    await scrub('stats-history-filter-year-rail', 22);
    expect(textOf(t, 'stats-history-filter-end-value'), '${now.year - 1}年');
    await t.tap(keyOf('stats-history-filter-start'));
    await t.pumpAndSettle();
    await scrub('stats-history-filter-year-rail', -22);
    expect(textOf(t, 'stats-history-filter-start-value'), '${now.year - 1}年');
    expect(textOf(t, 'stats-history-filter-summary'), '共 1 年');
    await t.tap(keyOf('stats-history-filter-apply'));
    await t.pumpAndSettle();
    expect(keyOf('stats-history-page'), findsOneWidget);
    expect(keyOf('stats-history-entry-$todayKey'), findsNothing);
    expect(keyOf('stats-history-entry-$prevMonthKey'), findsNothing);
    expect(keyOf('stats-history-entry-$prevYearKey'), findsOneWidget);

    await t.tap(keyOf('stats-history-filter'));
    await t.pumpAndSettle();
    expect(textOf(t, 'stats-history-filter-start-value'), '${now.year - 1}年');
    await t.tap(keyOf('stats-history-filter-reset'));
    await t.pumpAndSettle();
    expect(keyOf('stats-history-filter-year-rail'), findsNothing);
    expect(textOf(t, 'stats-history-filter-book-name'), '全部图书');
    expect(find.text('筛选记录'), findsOneWidget);
    await t.tapAt(const Offset(30, 30));
    await t.pumpAndSettle();
    expect(keyOf('stats-history-entry-$prevYearKey'), findsOneWidget);
    expect(keyOf('stats-history-entry-$todayKey'), findsNothing);

    await t.tap(keyOf('stats-history-filter'));
    await t.pumpAndSettle();
    expect(textOf(t, 'stats-history-filter-start-value'), '${now.year - 1}年');
    await t.tap(keyOf('stats-history-filter-reset'));
    await t.pumpAndSettle();
    await t.tap(keyOf('stats-history-filter-apply'));
    await t.pumpAndSettle();
    final historyScroll = t.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    historyScroll.position.jumpTo(0);
    await t.pumpAndSettle();
    expect(keyOf('stats-history-entry-$todayKey'), findsOneWidget);
    await revealKey(t, 'stats-history-entry-$prevYearKey');
    expect(keyOf('stats-history-entry-$prevYearKey'), findsOneWidget);
    historyScroll.position.jumpTo(0);
    await t.pumpAndSettle();

    await t.tap(keyOf('stats-history-filter'));
    await t.pumpAndSettle();
    await t.tap(keyOf('stats-history-filter-search'));
    await t.pumpAndSettle();
    expect(keyOf('stats-history-filter-search-input'), findsOneWidget);
    await t.enterText(keyOf('stats-history-filter-search-input'), '可能');
    await t.pumpAndSettle();
    expect(keyOf('stats-history-filter-match-${f.id(1)}'), findsNothing);
    expect(keyOf('stats-history-filter-match-${f.id(2)}'), findsOneWidget);
    await t.tap(keyOf('stats-history-filter-match-${f.id(2)}'));
    await t.pumpAndSettle();
    expect(keyOf('stats-history-filter-search-input'), findsNothing);
    expect(textOf(t, 'stats-history-filter-book-name'), '可能性的艺术');
    await t.tap(keyOf('stats-history-filter-apply'));
    await t.pumpAndSettle();
    expect(keyOf('stats-history-entry-$todayKey'), findsOneWidget);
    expect(keyOf('stats-history-entry-$prevMonthKey'), findsNothing);
    expect(
      find.descendant(of: dayEntry, matching: find.text('可能性的艺术')),
      findsWidgets,
    );
    expect(
      find.descendant(of: dayEntry, matching: find.text('置身事内')),
      findsNothing,
    );
    expect(
      find.descendant(of: dayEntry, matching: find.text('30 秒')),
      findsWidgets,
    );
    await disposeStats(t);
  });

  testWidgets(
    'history date sheet maps weekdays, records, today and applies a day filter',
    (t) async {
      final handle = t.ensureSemantics();
      final f = StatsFixture();
      final now = f.now;
      final todaySlot = DateTime(now.year, now.month, now.day, 8);
      f.add(1, todaySlot, 60000);
      f.books[f.id(1)]!['title'] = '置身事内';
      f.attach();
      await showStats(t, f, width: 360, height: 740);
      await tapKey(t, 'stats-history-entry');

      String full(DateTime d) =>
          '${d.year}年${d.month}月${d.day}日 · 星期${'一二三四五六日'[d.weekday - 1]}';
      final todayKey = keyDay(f.today);
      final targetDay = DateTime(now.year, now.month, now.day - 1);
      final targetKey = keyDay(targetDay);

      await t.tap(keyOf('stats-history-calendar'));
      await t.pumpAndSettle();
      expect(find.text('选择日期'), findsOneWidget);
      for (var i = 0; i < 7; i++) {
        expect(keyOf('stats-date-weekday-$i'), findsOneWidget);
      }
      final firstDay = DateTime(now.year, now.month, 1);
      final firstCell = keyOf('stats-date-day-${keyDay(firstDay)}');
      expect(firstCell, findsOneWidget);
      expect(
        t.getCenter(firstCell).dx,
        closeTo(
          t.getCenter(keyOf('stats-date-weekday-${firstDay.weekday - 1}')).dx,
          1,
        ),
      );
      expect(
        t.getCenter(keyOf('stats-date-day-$todayKey')).dx,
        closeTo(
          t.getCenter(keyOf('stats-date-weekday-${f.today.weekday - 1}')).dx,
          1,
        ),
      );
      expect(textOf(t, 'stats-date-info'), full(f.today));
      expect(keyOf('stats-date-record-$todayKey'), findsOneWidget);
      await evidence(t, '23-history-date');
      await t.tap(keyOf('stats-date-month-toggle'));
      await t.pumpAndSettle();
      expect(find.text('选择年月'), findsOneWidget);
      await evidence(t, '24-history-date-year-month');
      await t.tap(keyOf('stats-year-month-back'));
      await t.pumpAndSettle();
      expect(find.text('选择日期'), findsOneWidget);

      final tomorrow = DateTime(now.year, now.month, now.day + 1);
      final tomorrowKey = 'stats-date-day-${keyDay(tomorrow)}';
      if (keyOf(tomorrowKey).evaluate().isNotEmpty) {
        expect(
          t.getSemantics(keyOf(tomorrowKey)).label,
          contains('未来日期不可选择'),
        );
        await t.tap(keyOf(tomorrowKey), warnIfMissed: false);
        await t.pumpAndSettle();
        expect(textOf(t, 'stats-date-info'), full(f.today));
      }

      if (targetDay.month != now.month) {
        await t.tap(keyOf('stats-date-prev-month'));
        await t.pumpAndSettle();
      }
      final targetCell = keyOf('stats-date-day-$targetKey');
      expect(targetCell, findsOneWidget);
      expect(keyOf('stats-date-record-$targetKey'), findsNothing);
      await t.tap(targetCell);
      await t.pumpAndSettle();
      expect(textOf(t, 'stats-date-info'), full(targetDay));
      await t.tap(keyOf('stats-date-cancel'));
      await t.pumpAndSettle();
      expect(keyOf('stats-history-page'), findsOneWidget);
      expect(keyOf('stats-history-entry-$todayKey'), findsOneWidget);

      await t.tap(keyOf('stats-history-calendar'));
      await t.pumpAndSettle();
      expect(textOf(t, 'stats-date-info'), full(f.today));
      if (targetDay.month != now.month) {
        await t.tap(keyOf('stats-date-prev-month'));
        await t.pumpAndSettle();
      }
      await t.tap(keyOf('stats-date-day-$targetKey'));
      await t.pumpAndSettle();
      await t.tap(keyOf('stats-date-today'));
      await t.pumpAndSettle();
      expect(textOf(t, 'stats-date-info'), full(f.today));
      await t.tap(keyOf('stats-date-day-$targetKey'));
      await t.pumpAndSettle();
      await t.tap(keyOf('stats-date-confirm'));
      await t.pumpAndSettle();
      expect(keyOf('stats-history-page'), findsOneWidget);
      expect(keyOf('stats-history-entry-$todayKey'), findsNothing);
      expect(find.text('没有符合条件的阅读记录'), findsOneWidget);

      await t.tap(keyOf('stats-history-filter'));
      await t.pumpAndSettle();
      // The calendar day filter rides along untouched until time is edited.
      expect(
        textOf(t, 'stats-history-filter-summary'),
        '${targetDay.year}年${targetDay.month}月${targetDay.day}日',
      );
      expect(
        textOf(t, 'stats-history-filter-start-value'),
        '${targetDay.year}.${targetDay.month.toString().padLeft(2, '0')}',
      );
      await t.tap(keyOf('stats-history-filter-mode-all'));
      await t.pumpAndSettle();
      expect(keyOf('stats-history-filter-start-value'), findsNothing);
      await t.tap(keyOf('stats-history-filter-apply'));
      await t.pumpAndSettle();
      expect(keyOf('stats-history-entry-$todayKey'), findsOneWidget);
      handle.dispose();
      await disposeStats(t);
    },
  );

  testWidgets(
    'cross-year month range filters inclusively and rejects reversed ends',
    (t) async {
      final f = StatsFixture();
      final now = f.now;
      final pastMonth = now.month == 1 ? 12 : now.month - 1;
      final endYear = now.month == 1 ? now.year - 1 : now.year;
      final startYear = endYear - 1;
      final dEnd = DateTime(endYear, pastMonth, 10, 9);
      final dStart = DateTime(startYear, pastMonth, 10, 9);
      final dBefore = DateTime(startYear - 1, pastMonth, 10, 9);
      final dToday = DateTime(now.year, now.month, now.day, 8);
      f.add(1, dEnd, 60000);
      f.add(2, dStart, 60000);
      f.add(3, dBefore, 60000);
      f.add(1, dToday, 60000);
      f.books[f.id(1)]!['title'] = '书一';
      f.books[f.id(2)]!['title'] = '书二';
      f.books[f.id(3)]!['title'] = '书三';
      f.attach();
      await showStats(t, f, width: 360, height: 740);
      await tapKey(t, 'stats-history-entry');

      Future<void> scrub(String key, double dx) async {
        // Keep fling velocity near one step per second so inertia projection
        // stays below half a step and the snap lands on the dragged tick.
        final ms = (dx.abs() / 22 * 900).round().clamp(900, 30000);
        await t.timedDrag(
          keyOf(key),
          Offset(dx, 0),
          Duration(milliseconds: ms),
        );
        await t.pumpAndSettle();
      }

      String ym(int y, int m) => '$y.${m.toString().padLeft(2, '0')}';

      await t.tap(keyOf('stats-history-filter'));
      await t.pumpAndSettle();
      await t.tap(keyOf('stats-history-filter-mode-month'));
      await t.pumpAndSettle();
      // Start defaults to month 1 of the earliest history year; one forward
      // year step and (pastMonth - 1) month steps land on the range start.
      await scrub('stats-history-filter-year-rail', -22);
      if (pastMonth > 1) {
        await scrub('stats-history-filter-month-rail', -(pastMonth - 1) * 22.0);
      }
      expect(textOf(t, 'stats-history-filter-start-value'), ym(startYear, pastMonth));
      // End defaults to the current year/month, capped at the current month.
      await t.tap(keyOf('stats-history-filter-end'));
      await t.pumpAndSettle();
      if (now.month == 1) {
        await scrub('stats-history-filter-year-rail', 22);
        await scrub('stats-history-filter-month-rail', 22);
      } else {
        await scrub('stats-history-filter-month-rail', 22);
      }
      expect(textOf(t, 'stats-history-filter-end-value'), ym(endYear, pastMonth));
      expect(textOf(t, 'stats-history-filter-summary'), '共 13 个月');
      await t.tap(keyOf('stats-history-filter-apply'));
      await t.pumpAndSettle();
      expect(keyOf('stats-history-entry-${keyDay(dEnd)}'), findsOneWidget);
      expect(keyOf('stats-history-entry-${keyDay(dStart)}'), findsOneWidget);
      expect(keyOf('stats-history-entry-${keyDay(dBefore)}'), findsNothing);
      expect(keyOf('stats-history-entry-${keyDay(dToday)}'), findsNothing);

      // Reversed ends are rejected in place, never silently swapped.
      await t.tap(keyOf('stats-history-filter'));
      await t.pumpAndSettle();
      await t.tap(keyOf('stats-history-filter-end'));
      await t.pumpAndSettle();
      await scrub('stats-history-filter-year-rail', 44);
      expect(
        textOf(t, 'stats-history-filter-error'),
        '结束时间不能早于起始时间',
      );
      expect(
        t.widget<CupertinoButton>(keyOf('stats-history-filter-apply')).onPressed,
        isNull,
      );
      await t.tap(keyOf('stats-history-filter-reset'));
      await t.pumpAndSettle();
      await t.tap(keyOf('stats-history-filter-apply'));
      await t.pumpAndSettle();
      final historyScroll = t.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      historyScroll.position.jumpTo(0);
      await t.pumpAndSettle();
      expect(keyOf('stats-history-entry-${keyDay(dToday)}'), findsOneWidget);
      await disposeStats(t);
    },
  );

  testWidgets('specific day overrides month until month changes, keeping book', (
    t,
  ) async {
    final f = StatsFixture();
    final now = f.now;
    final todaySlot = DateTime(now.year, now.month, now.day, 8);
    f.add(1, todaySlot, 60000);
    f.add(2, todaySlot.add(const Duration(minutes: 10)), 30000);
    f.books[f.id(1)]!['title'] = '置身事内';
    f.books[f.id(2)]!['title'] = '可能性的艺术';
    f.attach();
    await showStats(t, f, width: 360, height: 740);
    await tapKey(t, 'stats-history-entry');

    await t.tap(keyOf('stats-history-filter'));
    await t.pumpAndSettle();
    // Book rail order is all books, then titles sorted ascending: one forward
    // step selects 可能性的艺术.
    await t.timedDrag(
      keyOf('stats-history-filter-book-rail'),
      const Offset(-26, 0),
      const Duration(milliseconds: 900),
    );
    await t.pumpAndSettle();
    expect(textOf(t, 'stats-history-filter-book-name'), '可能性的艺术');
    await t.tap(keyOf('stats-history-filter-apply'));
    await t.pumpAndSettle();
    final todayKey = keyDay(f.today);
    final dayEntry = keyOf('stats-history-entry-$todayKey');
    expect(
      find.descendant(of: dayEntry, matching: find.text('30 秒')),
      findsWidgets,
    );
    expect(
      find.descendant(of: dayEntry, matching: find.text('置身事内')),
      findsNothing,
    );

    await t.tap(keyOf('stats-history-calendar'));
    await t.pumpAndSettle();
    await t.tap(keyOf('stats-date-confirm'));
    await t.pumpAndSettle();
    expect(dayEntry, findsOneWidget);
    expect(
      find.descendant(of: dayEntry, matching: find.text('可能性的艺术')),
      findsWidgets,
    );

    await t.tap(keyOf('stats-history-filter'));
    await t.pumpAndSettle();
    // The calendar day stays selected until time itself is edited; the book
    // choice is independent and survives that edit.
    expect(
      textOf(t, 'stats-history-filter-summary'),
      '${now.year}年${now.month}月${now.day}日',
    );
    expect(textOf(t, 'stats-history-filter-book-name'), '可能性的艺术');
    if (now.month > 1) {
      await t.timedDrag(
        keyOf('stats-history-filter-month-rail'),
        const Offset(22, 0),
        const Duration(milliseconds: 900),
      );
      await t.pumpAndSettle();
      // Both ends default to the calendar month; move the end along so the
      // range is the previous month only.
      await t.tap(keyOf('stats-history-filter-end'));
      await t.pumpAndSettle();
      await t.timedDrag(
        keyOf('stats-history-filter-month-rail'),
        const Offset(22, 0),
        const Duration(milliseconds: 900),
      );
    } else {
      // January has a single-month rail in the current year; move the year
      // instead (wraps to the previous year), which also clears the day.
      await t.timedDrag(
        keyOf('stats-history-filter-year-rail'),
        const Offset(22, 0),
        const Duration(milliseconds: 900),
      );
    }
    await t.pumpAndSettle();
    expect(
      textOf(t, 'stats-history-filter-summary'),
      isNot(contains('日')),
    );
    expect(textOf(t, 'stats-history-filter-book-name'), '可能性的艺术');
    await t.tap(keyOf('stats-history-filter-apply'));
    await t.pumpAndSettle();
    expect(dayEntry, findsNothing);
    expect(find.text('没有符合条件的阅读记录'), findsOneWidget);

    await t.tap(keyOf('stats-history-filter'));
    await t.pumpAndSettle();
    await t.tap(keyOf('stats-history-filter-reset'));
    await t.pumpAndSettle();
    expect(textOf(t, 'stats-history-filter-book-name'), '全部图书');
    expect(keyOf('stats-history-filter-year-rail'), findsNothing);
    await t.tap(keyOf('stats-history-filter-apply'));
    await t.pumpAndSettle();
    expect(dayEntry, findsOneWidget);
    expect(
      find.descendant(of: dayEntry, matching: find.text('置身事内')),
      findsWidgets,
    );
    await disposeStats(t);
  });

  testWidgets('history sheets dismiss downward without applying changes', (
    t,
  ) async {
    final f = StatsFixture();
    final now = f.now;
    f.add(1, DateTime(now.year, now.month, now.day, 8), 60000);
    f.attach();
    await showStats(t, f, width: 360, height: 740);
    await tapKey(t, 'stats-history-entry');

    await t.tap(keyOf('stats-history-calendar'));
    await t.pumpAndSettle();
    expect(find.text('选择日期'), findsOneWidget);
    await t.drag(keyOf('stats-date-title'), const Offset(0, 260));
    await t.pumpAndSettle();
    expect(find.text('选择日期'), findsNothing);
    expect(keyOf('stats-history-page'), findsOneWidget);

    await t.tap(keyOf('stats-history-filter'));
    await t.pumpAndSettle();
    await t.tap(keyOf('stats-history-filter-mode-month'));
    await t.pumpAndSettle();
    expect(keyOf('stats-history-filter-month-rail'), findsOneWidget);
    await t.drag(keyOf('stats-history-filter-title'), const Offset(0, 260));
    await t.pumpAndSettle();
    expect(find.text('筛选记录'), findsNothing);
    expect(keyOf('stats-history-page'), findsOneWidget);

    await t.tap(keyOf('stats-history-filter'));
    await t.pumpAndSettle();
    expect(keyOf('stats-history-filter-month-rail'), findsNothing);
    expect(textOf(t, 'stats-history-filter-book-name'), '全部图书');
    await disposeStats(t);
  });

  testWidgets('history diary fits 320dp at 200 percent in dark mode', (
    t,
  ) async {
    final f = StatsFixture();
    final slot = DateTime(f.now.year, f.now.month, f.now.day, 8);
    f.add(1, slot, 90000);
    f.add(2, slot.add(const Duration(minutes: 10)), 30000);
    f.books[f.id(1)]!['title'] = '置身事内';
    f.books[f.id(2)]!['title'] = '可能性的艺术';
    f.attach();
    await showStats(
      t,
      f,
      width: 320,
      height: 640,
      scale: 2,
      brightness: Brightness.dark,
    );
    expect(period(t), 4);
    expect(t.takeException(), isNull);
    await tapKey(t, 'stats-history-entry');
    expect(keyOf('stats-history-page'), findsOneWidget);
    expect(find.text('阅读历史'), findsOneWidget);
    expect(keyOf('stats-history-entry-${keyDay(f.today)}'), findsOneWidget);
    expect(t.takeException(), isNull);
    await evidence(t, '22-history-dark-2x');

    await t.tap(keyOf('stats-history-filter'));
    await t.pumpAndSettle();
    expect(find.text('筛选记录'), findsOneWidget);
    expect(t.takeException(), isNull);
    final applyRect = t.getRect(keyOf('stats-history-filter-apply'));
    expect(applyRect.bottom, lessThanOrEqualTo(640));
    expect(applyRect.right, lessThanOrEqualTo(320));
    await evidence(t, '23-history-filter-2x');
    await t.tap(keyOf('stats-history-filter-mode-month'));
    await t.pumpAndSettle();
    expect(keyOf('stats-history-filter-year-rail'), findsOneWidget);
    expect(keyOf('stats-history-filter-month-rail'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.drag(keyOf('stats-history-filter-title'), const Offset(0, 300));
    await t.pumpAndSettle();

    await t.tap(keyOf('stats-history-calendar'));
    await t.pumpAndSettle();
    expect(find.text('选择日期'), findsOneWidget);
    expect(t.takeException(), isNull);
    await evidence(t, '24-history-date-dark-2x');
    await t.tap(keyOf('stats-date-month-toggle'));
    await t.pumpAndSettle();
    expect(find.text('选择年月'), findsOneWidget);
    expect(keyOf('stats-year-month-picker-month-12'), findsOneWidget);
    expect(t.takeException(), isNull);
    await evidence(t, '25-history-date-year-month-dark-2x');
    await t.tap(keyOf('stats-year-month-back'));
    await t.pumpAndSettle();
    await t.tap(keyOf('stats-date-cancel'));
    await t.pumpAndSettle();
    await disposeStats(t);
  });

  testWidgets('single-book profile keeps its all-time default', (t) async {
    final f = StatsFixture();
    f.add(1, DateTime(f.now.year, f.now.month, f.now.day, 9), 30 * 60000);
    f.attach();
    await showStats(t, f, width: 360, height: 740, bookId: f.id(1));
    expect(period(t), 4);
    expect(find.text('当前阅读位置'), findsOneWidget);
    await disposeStats(t);
  });

  testWidgets('render narrow month and dark week captures', (t) async {
    final f = StatsFixture();
    seedSyntheticWeek(f);
    f.attach();
    await showStats(t, f, width: 320, height: 640);
    await choose(t, '每月');
    expect(period(t), 2);
    expect(find.text('本月阅读'), findsNothing);
    expect(textOf(t, 'stats-date-range'), '${f.now.year}年${f.now.month}月');
    expect(t.takeException(), isNull);
    await evidence(t, '13-narrow-month');
    await disposeStats(t);

    final dark = StatsFixture();
    seedSyntheticWeek(dark);
    dark.attach();
    await showStats(
      t,
      dark,
      width: 360,
      height: 740,
      brightness: Brightness.dark,
    );
    expect(period(t), 4);
    await choose(t, '每周');
    expect(period(t), 1);
    expect(find.text('2 小时 18 分钟'), findsOneWidget);
    expect(t.takeException(), isNull);
    await evidence(t, '14-dark-week');
    await choose(t, '每年');
    expect(period(t), 3);
    expect(keyOf('stats-year-heatmap'), findsOneWidget);
    expect(t.takeException(), isNull);
    await evidence(t, '18-dark-year');
    await disposeStats(t);
  });

  testWidgets('render empty overview capture', (t) async {
    final f = StatsFixture();
    f.book(1);
    f.attach();
    await showStats(t, f, width: 360, height: 740);
    expect(find.text('暂无计时时长'), findsOneWidget);
    await evidence(t, '12-empty');
    await disposeStats(t);
  });
}
