import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/leaf_stats_fixture.dart';

String textOf(WidgetTester t, String key) {
  final widget = t.widget(keyOf(key));
  if (widget is Text) {
    final text = widget.data ?? widget.textSpan?.toPlainText() ?? '';
    return text.replaceAll('\u00A0', ' ');
  }
  throw StateError('$key is not a Text widget');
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

Future<void> openBookDay(
  WidgetTester t,
  StatsFixture f, {
  double width = 390,
  double height = 844,
  double scale = 1,
  Brightness brightness = Brightness.light,
}) async {
  await showStats(
    t,
    f,
    width: width,
    height: height,
    scale: scale,
    brightness: brightness,
    bookId: f.id(1),
    embedded: false,
    canPop: true,
  );
  await tapKey(t, 'stats-archive-period-0');
  await tapKey(t, 'stats-archive-record-row');
  expect(keyOf('stats-day-page'), findsOneWidget);
}

Future<void> openOverviewToday(WidgetTester t, StatsFixture f) async {
  await showStats(t, f, width: 390, height: 1000);
  await t.tap(keyOf('stats-period-1'));
  await t.pumpAndSettle();
  await revealKey(t, 'stats-histogram-hit-zone');
  final rect = t.getRect(keyOf('stats-histogram-hit-zone'));
  final index = f.today.weekday - 1;
  await t.tapAt(Offset(rect.left + (index + .5) / 7 * rect.width, rect.center.dy));
  await t.pumpAndSettle();
  await tapKey(t, 'stats-day-record');
  expect(keyOf('stats-day-page'), findsOneWidget);
}

int colorValue(Color color) => color.toARGB32();

int hourColor(WidgetTester t, int hour) {
  final container = t.widget<Container>(keyOf('stats-day-hour-$hour'));
  return colorValue((container.decoration as BoxDecoration).color!);
}

int barColor(WidgetTester t, String keyName) {
  final decorated = t.widget<DecoratedBox>(
    keyOf('stats-day-bar-fill-$keyName'),
  );
  return colorValue((decorated.decoration as BoxDecoration).color!);
}

void main() {
  testWidgets('day page shows total, real hour matrix and proportional records', (
    t,
  ) async {
    final f = StatsFixture();
    final today = f.today;
    void add(int h, int m, int s, int ms) =>
        f.add(1, DateTime(today.year, today.month, today.day, h, m, s), ms);
    add(2, 27, 0, 28699);
    add(2, 32, 0, 65281);
    add(2, 44, 7, 6345);
    add(5, 12, 0, 187796);
    add(5, 56, 0, 124375);
    add(6, 58, 13, 38414);
    f.books[f.id(1)]!.addAll(<String, dynamic>{
      'title': '新民间老八门前传',
      'author': '黑色枷锁',
    });
    f.attach();
    await openBookDay(t, f, height: 1100);

    expect(find.text('当日阅读'), findsOneWidget);
    expect(keyOf('stats-view-day'), findsNothing);
    expect(find.text('查看当日统计'), findsNothing);
    expect(find.text('详细记录'), findsNothing);
    expect(
      textOf(t, 'stats-day-date'),
      '${today.year.toString().padLeft(4, '0')}.'
      '${today.month.toString().padLeft(2, '0')}.'
      '${today.day.toString().padLeft(2, '0')}',
    );
    expect(
      textOf(t, 'stats-day-weekday'),
      '星期${'一二三四五六日'[today.weekday - 1]}',
    );
    expect(textOf(t, 'stats-day-total-text'), '7 分 30 秒');
    expect(textOf(t, 'stats-day-book-count'), '1 本书');
    expect(textOf(t, 'stats-day-session-count'), '6 次阅读');
    expect(textOf(t, 'stats-day-books-heading'), '阅读书籍 · 1');

    for (var hour = 0; hour < 24; hour++) {
      expect(keyOf('stats-day-hour-$hour'), findsOneWidget);
    }
    expect(hourColor(t, 5), 0xFF345C9D);
    expect(hourColor(t, 2), 0xFF8BA6C9);
    expect(hourColor(t, 6), 0xFFB6C9E1);
    expect(hourColor(t, 0), 0xFFEFF1F3);
    expect(hourColor(t, 23), 0xFFEFF1F3);
    final gridLabel = t
        .widget<Semantics>(keyOf('stats-day-hour-grid'))
        .properties
        .label!;
    expect(gridLabel, startsWith('按小时阅读时长：'));
    expect(gridLabel, contains('02:00，1 分钟 40 秒'));
    expect(gridLabel, contains('05:00，5 分钟 12 秒'));
    expect(gridLabel, contains('06:00，38 秒'));

    expect(textOf(t, 'stats-day-book-title-${f.id(1)}'), '新民间老八门前传');
    expect(textOf(t, 'stats-day-book-author-${f.id(1)}'), '黑色枷锁');
    expect(textOf(t, 'stats-day-book-duration-${f.id(1)}'), '7 分钟 30 秒');

    // Records are descending and keep the stable three-column grid.
    final order = ['event-6', 'event-5', 'event-4', 'event-3', 'event-2', 'event-1'];
    for (var i = 1; i < order.length; i++) {
      expect(
        t.getTopLeft(keyOf('stats-day-item-${order[i - 1]}')).dy,
        lessThan(t.getTopLeft(keyOf('stats-day-item-${order[i]}')).dy),
      );
    }
    double bar(String keyName) => t
        .widget<FractionallySizedBox>(keyOf('stats-day-bar-$keyName'))
        .widthFactor!;
    expect(bar('event-4'), 1);
    expect(bar('event-5'), closeTo(124375 / 187796, .0001));
    expect(bar('event-6'), closeTo(38414 / 187796, .0001));
    expect(bar('event-3'), closeTo(6345 / 187796, .0001));
    expect(bar('event-2'), closeTo(65281 / 187796, .0001));
    expect(bar('event-1'), closeTo(28699 / 187796, .0001));
    expect(barColor(t, 'event-4'), 0xFF345C9D);
    expect(barColor(t, 'event-5'), 0xFFA5BBD6);
    expect(textOf(t, 'stats-day-time-event-4'), '05:12');
    expect(textOf(t, 'stats-day-duration-event-4'), '3 分钟 7 秒');

    // Progressive disclosure: exact spans and milliseconds start hidden.
    expect(find.text('实际阅读'), findsNothing);
    expect(find.text('明细'), findsOneWidget);
    expect(find.text('收起'), findsNothing);
    expect(keyOf('stats-day-exact-event-4'), findsNothing);
    expect(find.textContaining('796 毫秒'), findsNothing);
    expect(
      t.getSize(keyOf('stats-day-toggle-${f.id(1)}')).height,
      greaterThanOrEqualTo(48),
    );
    await evidence(t, '30-day-page-default');

    await tapKey(t, 'stats-day-toggle-${f.id(1)}');
    expect(find.text('收起'), findsOneWidget);
    expect(find.text('明细'), findsNothing);
    expect(find.text('实际阅读'), findsNothing);
    expect(keyOf('stats-day-exact-event-4'), findsOneWidget);
    expect(textOf(t, 'stats-day-span-event-4'), '05:12–05:15');
    expect(textOf(t, 'stats-day-exact-event-4'), '3 分钟 7 秒 796 毫秒');
    expect(keyOf('stats-day-exact-event-1'), findsOneWidget);
    expect(keyOf('stats-day-exact-event-6'), findsOneWidget);
    expect(bar('event-4'), 1);
    expect(bar('event-5'), closeTo(124375 / 187796, .0001));
    await evidence(t, '31-day-page-expanded');

    await tapKey(t, 'stats-day-toggle-${f.id(1)}');
    expect(find.text('明细'), findsOneWidget);
    expect(find.text('收起'), findsNothing);
    expect(keyOf('stats-day-exact-event-4'), findsNothing);

    // Book summary enters the real archive route; a record opens session detail.
    await tapKey(t, 'stats-day-book-${f.id(1)}');
    expect(keyOf('stats-archive-page'), findsOneWidget);
    Navigator.of(t.element(keyOf('stats-archive-page'))).pop();
    await t.pumpAndSettle();
    expect(keyOf('stats-day-page'), findsOneWidget);
    await tapKey(t, 'stats-session-event-4');
    expect(keyOf('stats-session-page'), findsOneWidget);
    Navigator.of(t.element(keyOf('stats-session-page'))).pop();
    await t.pumpAndSettle();
    expect(keyOf('stats-day-page'), findsOneWidget);
    await disposeStats(t);
  });

  testWidgets('each book expands its own details independently', (t) async {
    final f = StatsFixture();
    final today = f.today;
    DateTime at(int h, int m) =>
        DateTime(today.year, today.month, today.day, h, m);
    f.add(1, at(8, 0), 60000);
    f.add(1, at(9, 30), 121500);
    f.add(2, at(10, 0), 30000);
    f.books[f.id(1)]!['title'] = '第一本书';
    f.books[f.id(2)]!['title'] = '第二本书';
    f.attach();
    await openOverviewToday(t, f);

    expect(textOf(t, 'stats-day-book-count'), '2 本书');
    expect(textOf(t, 'stats-day-session-count'), '3 次阅读');
    expect(textOf(t, 'stats-day-books-heading'), '阅读书籍 · 2');
    expect(
      t.getTopLeft(keyOf('stats-day-book-${f.id(1)}')).dy,
      lessThan(t.getTopLeft(keyOf('stats-day-book-${f.id(2)}')).dy),
    );
    expect(find.text('明细'), findsNWidgets(2));
    expect(find.text('收起'), findsNothing);

    await tapKey(t, 'stats-day-toggle-${f.id(1)}');
    expect(find.text('收起'), findsOneWidget);
    expect(find.text('明细'), findsOneWidget);
    expect(keyOf('stats-day-exact-event-2'), findsOneWidget);
    expect(keyOf('stats-day-exact-event-3'), findsNothing);
    expect(find.textContaining('500 毫秒'), findsOneWidget);
    expect(textOf(t, 'stats-day-exact-event-1'), '1 分钟');

    await tapKey(t, 'stats-day-toggle-${f.id(2)}');
    expect(find.text('收起'), findsNWidgets(2));
    expect(keyOf('stats-day-exact-event-3'), findsOneWidget);
    expect(textOf(t, 'stats-day-exact-event-3'), '30 秒');

    await tapKey(t, 'stats-day-toggle-${f.id(1)}');
    expect(find.text('收起'), findsOneWidget);
    expect(find.text('明细'), findsOneWidget);
    expect(keyOf('stats-day-exact-event-2'), findsNothing);
    expect(keyOf('stats-day-exact-event-3'), findsOneWidget);
    await disposeStats(t);
  });

  testWidgets('empty day keeps zero totals and all-gray hours', (t) async {
    final f = StatsFixture();
    final yesterday = DateTime(
      f.today.year,
      f.today.month,
      f.today.day - 1,
      8,
    );
    f.add(1, yesterday, 60000);
    f.books[f.id(1)]!['title'] = '只读过昨天的书';
    f.attach();
    await openBookDay(t, f);

    expect(textOf(t, 'stats-day-total-text'), '0 分 00 秒');
    expect(textOf(t, 'stats-day-book-count'), '0 本书');
    expect(textOf(t, 'stats-day-session-count'), '0 次阅读');
    expect(textOf(t, 'stats-day-books-heading'), '阅读书籍 · 0');
    expect(textOf(t, 'stats-day-empty'), '当天还没有阅读记录');
    expect(
      t.widget<Semantics>(keyOf('stats-day-hour-grid')).properties.label,
      '暂无阅读时段',
    );
    for (var hour = 0; hour < 24; hour++) {
      expect(hourColor(t, hour), 0xFFEFF1F3);
    }
    expect(find.text('明细'), findsNothing);
    await disposeStats(t);
  });

  testWidgets('missing-hour bin falls back to session start hour', (t) async {
    final f = StatsFixture();
    final today = f.today;
    f.add(1, DateTime(today.year, today.month, today.day, 6, 30), 120000);
    f.emptyHours = true;
    f.attach();
    await openBookDay(t, f);

    expect(hourColor(t, 6), 0xFF345C9D);
    for (var hour = 0; hour < 24; hour++) {
      if (hour == 6) continue;
      expect(hourColor(t, hour), 0xFFEFF1F3);
    }
    expect(
      t.widget<Semantics>(keyOf('stats-day-hour-grid')).properties.label,
      startsWith('按开始小时归类：'),
    );
    await disposeStats(t);
  });

  testWidgets('load failure retries without showing zero data', (t) async {
    final f = StatsFixture();
    final today = f.today;
    f.add(1, DateTime(today.year, today.month, today.day, 8), 61000);
    f.attach();
    await showStats(
      t,
      f,
      bookId: f.id(1),
      embedded: false,
      canPop: true,
    );
    await tapKey(t, 'stats-archive-period-0');
    f.failHistorySlices = true;
    await tapKey(t, 'stats-archive-record-row');
    expect(keyOf('stats-day-page'), findsOneWidget);
    expect(find.text('无法读取，重试'), findsOneWidget);
    expect(keyOf('stats-day-total'), findsNothing);
    expect(find.textContaining('0 本书'), findsNothing);

    f.failHistorySlices = false;
    await tapKey(t, 'stats-day-retry');
    expect(textOf(t, 'stats-day-total-text'), '1 分 01 秒');
    expect(textOf(t, 'stats-day-book-count'), '1 本书');
    await disposeStats(t);
  });

  testWidgets('small dark 2x text with long titles and hour totals does not overflow', (
    t,
  ) async {
    final f = StatsFixture();
    final today = f.today;
    f.add(
      1,
      DateTime(today.year, today.month, today.day, 8),
      3909000,
    );
    f.add(
      1,
      DateTime(today.year, today.month, today.day, 9, 30),
      30000,
    );
    f.books[f.id(1)]!.addAll(<String, dynamic>{
      'title': '这是一本名字特别特别长的书用来验证自然换行不会挤压封面或产生横向溢出',
      'author': '一位名字也很长的作者用来验证作者行不会造成溢出',
    });
    f.attach();
    await openBookDay(
      t,
      f,
      width: 320,
      height: 844,
      scale: 2,
      brightness: Brightness.dark,
    );
    expect(t.takeException(), isNull);
    expect(
      colorValue(
        t.widget<CupertinoPageScaffold>(keyOf('stats-day-page')).backgroundColor!,
      ),
      0xFF151517,
    );
    expect(textOf(t, 'stats-day-total-text'), '1 小时 5 分 39 秒');
    expect(hourColor(t, 0), 0xFF26272C);
    expect(hourColor(t, 8), 0xFF8FB2EC);
    expect(hourColor(t, 9), 0xFF33465F);
    await evidence(t, '32-day-page-dark-320-2x');

    await tapKey(t, 'stats-day-toggle-${f.id(1)}');
    expect(t.takeException(), isNull);
    expect(textOf(t, 'stats-day-exact-event-1'), '1 小时 5 分钟 9 秒');
    await evidence(t, '33-day-page-dark-320-2x-expanded');
    await disposeStats(t);
  });
}
