import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:leaf/engine.dart';
import 'package:leaf/main.dart' as app;

void main() {
  group('TXT 解析与大文件导入', () {
    test('plain 保留中文与特殊字符并按章节标题切分', () {
      final book = plain('测试', '第一章 开始\r\n第一段“引号”与——破折号。\r\n\r\n第二章 继续\n末行 𠀀');
      expect(book.title, '测试');
      expect(book.text, '第一章 开始\n第一段“引号”与——破折号。\n第二章 继续\n末行 𠀀');
      expect(book.blocks.first.level, 1);
      expect(book.blocks[1].level, 0);
      expect(book.blocks.last.text, '末行 𠀀');
      expect(book.toc.map((row) => row.$2), ['第一章 开始', '第二章 继续']);
      expect(book.toc.first.$1, 0);
      expect(() => Book('空书').finish(), throwsFormatException);
    });

    test('大 TXT worker 正常读取 UTF-8 并规范化换行', () async {
      final temp = Directory.systemTemp.createTempSync('leaf-txt-worker-');
      addTearDown(() {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      });
      final path = '${temp.path}/book.txt';
      File(path).writeAsStringSync('第一章 起点\r\n中文段落，含“引号”。\r\n第二段');
      final book = await app.openLargeUtf8TxtWorker(('大文件', path));
      expect(book.title, '大文件');
      expect(book.text, '第一章 起点\n中文段落，含“引号”。\n第二段');
      expect(book.blocks.first.level, 1);
      expect(book.length, book.text.length);
    });

    test('大 TXT worker 拒绝空文件、超限文件、NUL、非法 UTF-8 与超长单行', () async {
      final temp = Directory.systemTemp.createTempSync('leaf-txt-invalid-');
      addTearDown(() {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      });
      Future<Book> run(String name, void Function(File) write) {
        final file = File('${temp.path}/$name');
        write(file);
        return app.openLargeUtf8TxtWorker((name, file.path));
      }

      await expectLater(
        run('empty.txt', (file) => file.writeAsBytesSync(const [])),
        throwsA(isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('16 MiB'),
        )),
      );
      await expectLater(
        run('huge.txt', (file) {
          final raf = file.openSync(mode: FileMode.write);
          raf.truncateSync(app.largeTxtMaxBytes + 1);
          raf.closeSync();
        }),
        throwsA(isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('16 MiB'),
        )),
      );
      await expectLater(
        run('nul.txt', (file) => file.writeAsBytesSync([0x41, 0x00, 0x42])),
        throwsA(isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('UTF-8'),
        )),
      );
      await expectLater(
        run('bad-utf8.txt', (file) => file.writeAsBytesSync([0xc3, 0x28])),
        throwsA(isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('仅支持 UTF-8'),
        )),
      );
      await expectLater(
        run('long-line.txt', (file) => file.writeAsStringSync('a' * 8193)),
        throwsA(isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('8192'),
        )),
      );
    });
  });

  group('阅读会话计时（可控起点）', () {
    test('不足 5 秒不计时，跨午夜按民事日期与小时切分并合并连续段', () {
      final events = <dynamic>[];
      final session = Session(
        events,
        'book',
        0,
        1000,
        DateTime(2024, 2, 28, 23, 59, 50),
        'visit',
      );
      session.pulse(2000);
      expect(events, isEmpty);
      session.pulse(3000, interaction: true);
      expect(events, isEmpty);
      session.pulse(12000);
      expect(events, hasLength(2));
      expect(events[0]['day'], '2024-02-28');
      expect(events[0]['hour'], 23);
      expect(events[0]['ms'], 10000);
      expect(events[1]['day'], '2024-02-29');
      expect(events[1]['hour'], 0);
      expect(events[1]['ms'], 2000);
      expect(events[0]['visit'], 'visit');
      expect(events[1]['segment'], isNot(events[0]['segment']));

      // 同一小时内继续累计应合并到上一条事件，而不是重复新建。
      session.pulse(18000);
      expect(events, hasLength(2));
      expect(events.last['ms'], 8000);
      // 早于已记录进度的脉冲（乱序/重试）被忽略。
      session.pulse(15000);
      expect(events.last['ms'], 8000);
    });

    test('交互延长活跃窗口，非活跃间隔不计入阅读时长', () {
      final events = <dynamic>[];
      final start = DateTime(2024, 3, 1, 10);
      final session = Session(events, 'book', 0, 1000, start, 'visit');
      session.pulse(5000, interaction: true);
      expect(events.single['ms'], 5000);
      // 无交互时活跃窗口在 120000 截止；上一步交互将其延长到 125000。
      session.pulse(124000);
      final total = events.fold<int>(0, (sum, row) => sum + (row['ms'] as int));
      expect(total, 124000);
      expect(events, hasLength(1));

      // 旧活跃窗口在 125000 截止；到 300000 才再次交互，中间间隔不计入。
      session.pulse(300000, interaction: true);
      double sum() => events.fold<double>(
        0,
        (total, row) => total + (row['ms'] as int),
      );
      expect(sum(), 125000);
      // 新窗口从交互时刻 300000 开始，完整覆盖后续 120 秒。
      session.pulse(420000);
      expect(sum(), 245000);
      expect(session.elapsed, 420000);
    });

    test('不同活跃窗口与迟到交互永远不回填非活跃间隔', () {
      final events = <dynamic>[];
      final session = Session(
        events,
        'book',
        0,
        1000,
        DateTime(2024, 3, 1, 10),
        'visit',
      );
      session.pulse(10000);
      expect(session.activeUntil, 120000);
      expect(events.single['ms'], 10000);
      session.pulse(200000);
      expect(events.single['ms'], 120000);
      session.pulse(300000, interaction: true);
      expect(
        events.fold<int>(0, (sum, row) => sum + (row['ms'] as int)),
        120000,
      );
      // 交互时刻 300000 开启的新窗口到 420000 截止；到 510000 才采样时
      // 只补记窗口内 120 秒，不把 420000..510000 的非活跃间隔计入。
      session.pulse(510000);
      expect(
        events.fold<int>(0, (sum, row) => sum + (row['ms'] as int)),
        240000,
      );
      session.pulse(520000);
      expect(
        events.fold<int>(0, (sum, row) => sum + (row['ms'] as int)),
        240000,
      );
    });
  });

  group('引擎基础不变量', () {
    test('coverage 合并重叠区间、按 visit 累加并按 limit 截断', () {
      final rows = [
        {'id': 'a', 'visit': 'v1', 'a': 0, 'b': 100, 'ms': 3000},
        {'id': 'a', 'visit': 'v1', 'a': 0, 'b': 100, 'ms': 3000},
        {'id': 'a', 'visit': 'v2', 'a': 20, 'b': 80, 'ms': 1000},
        {'id': 'a', 'a': 80, 'b': 150, 'ms': 5000},
        {'id': 'a', 'a': 140, 'b': 200, 'ms': 4999},
        {'id': 'a', 'a': 10, 'b': 30, 'ms': 5000},
      ];
      // 有效区间为 [0,100]（v1 两次 3 秒累加）、[10,30] 与 [80,150]，
      // 合并后覆盖 [0,150]。
      expect(coverage(rows), 150);
      expect(coverage(rows, limit: 160), 150);
      expect(coverage(rows, limit: 120), 120);
      expect(coverage(const []), 0);
    });

    test('cluster 不拆开代理对，越界位置返回末尾空区间', () {
      const text = 'A𠀀B';
      expect(cluster(text, 0), (0, 1));
      expect(cluster(text, 1), (1, 3));
      expect(cluster(text, 2), (1, 3));
      expect(cluster(text, 3), (3, 4));
      expect(cluster(text, 99), (text.length, text.length));
    });

    test('Book.pageAt 处理首尾、空页表与精确边界', () {
      final book = plain('页码', '第一页\n第二页\n第三页');
      final starts = [0, 4, 8];
      expect(book.pageAt(starts, -5), 0);
      expect(book.pageAt(starts, 0), 0);
      expect(book.pageAt(starts, 3), 0);
      expect(book.pageAt(starts, 4), 1);
      expect(book.pageAt(starts, 8), 2);
      expect(book.pageAt(starts, 9999), 2);
      expect(book.pageAt(const [], 0), 0);
    });
  });
}
