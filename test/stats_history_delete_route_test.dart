import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/leaf_stats_fixture.dart';

String textOf(WidgetTester t, String key) {
  final widget = t.widget(keyOf(key)) as Text;
  return widget.data ?? widget.textSpan?.toPlainText() ?? '';
}

void main() {
  testWidgets('真实统计路由：详情只读、两层删除、取消/失败保序、单条与整会话互不误删', (t) async {
    final f = StatsFixture();
    final t0 = f.today.add(const Duration(hours: 8));
    f.add(1, t0, 5000);
    f.add(1, t0.add(const Duration(seconds: 12)), 7000);
    f.add(2, t0.add(const Duration(minutes: 5)), 6000);
    f.attach();
    await showStats(t, f);
    await t.tap(keyOf('stats-period-1'));
    await t.pumpAndSettle();
    await revealKey(t, 'stats-histogram-hit-zone');
    final rect = t.getRect(keyOf('stats-histogram-hit-zone'));
    final index = f.today.weekday - 1;
    await t.tapAt(
      Offset(rect.left + (index + .5) / 7 * rect.width, rect.center.dy),
    );
    await t.pumpAndSettle();
    await tapKey(t, 'stats-day-record');
    expect(keyOf('stats-day-page'), findsOneWidget);
    await tapKey(t, 'stats-session-event-1');
    expect(keyOf('stats-session-page'), findsOneWidget);
    expect(keyOf('stats-raw-actions-2'), findsNothing);
    expect(f.rows.map((r) => r['rid']), [1, 2, 3]);
    expect(find.text('确认删除'), findsNothing);
    await tapKey(t, 'stats-raw-toggle');
    Future<void> raw2() async {
      await tapKey(t, 'stats-raw-actions-2');
      await t.tap(find.text('删除此条原始记录'));
      await t.pumpAndSettle();
      expect(find.textContaining('将删除 1 条原始记录，实际阅读 7 秒'), findsOneWidget);
    }

    await raw2();
    await t.tap(find.text('取消').last);
    await t.pumpAndSettle();
    expect(f.revision, 1);
    expect(f.rows.map((r) => r['rid']), [1, 2, 3]);

    f.failNextDelete = true;
    await raw2();
    await tapKey(t, 'stats-delete-confirm');
    expect(find.textContaining('未完成删除'), findsOneWidget);
    await t.tap(find.text('好'));
    await t.pumpAndSettle();
    expect(f.rows.map((r) => r['rid']), [1, 2, 3]);
    expect(f.revision, 1);

    await raw2();
    await tapKey(t, 'stats-delete-confirm');
    expect(keyOf('stats-day-page'), findsOneWidget);
    expect(f.rows.map((r) => r['rid']), [1, 3]);
    expect(f.revision, 2);
    expect(find.text('实际阅读 5 秒'), findsNothing);
    expect(find.text('实际阅读 6 秒'), findsNothing);
    expect(textOf(t, 'stats-day-duration-event-1'), '5 秒');
    expect(textOf(t, 'stats-day-duration-event-3'), '6 秒');

    await tapKey(t, 'stats-session-event-1');
    await tapKey(t, 'stats-session-actions');
    await t.tap(find.text('删除整次阅读'));
    await t.pumpAndSettle();
    expect(find.textContaining('将删除 1 条原始记录，实际阅读 5 秒'), findsOneWidget);
    await tapKey(t, 'stats-delete-confirm');
    expect(f.rows.map((r) => r['rid']), [3]);
    expect(f.revision, 3);
    expect(f.deleteModes, [false, true]);
    expect(keyOf('stats-day-page'), findsOneWidget);
    expect(find.text('实际阅读 6 秒'), findsNothing);
    expect(keyOf('stats-day-duration-event-1'), findsNothing);
    expect(textOf(t, 'stats-day-duration-event-3'), '6 秒');
    expect(textOf(t, 'stats-day-book-duration-${f.id(2)}'), '6 秒');
    expect(keyOf('stats-day-book-duration-${f.id(1)}'), findsNothing);
    await disposeStats(t);
  });
}
