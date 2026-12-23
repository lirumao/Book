import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leaf/engine.dart';
import 'package:leaf/main.dart' as app;
import 'package:leaf/section_store.dart';

Book _longBook({int paragraphs = 90}) {
  final text = [
    '第一章 起点',
    for (var i = 0; i < paragraphs; i++)
      '第$i段 公元1587年，在中国为明万历十五年，论干支则为丁亥，属猪。'
          '这一年的朝廷、边关与市井都在缓慢变化，普通人的日子仍按节气推进。',
    '第二章 转折',
    for (var i = 0; i < paragraphs; i++)
      '后段$i 春去秋来，山河依旧。书页翻动之间，段落边界与章节起点必须保持稳定。',
    '第三章 收束',
    for (var i = 0; i < paragraphs; i++)
      '末段$i 故事终有尽头，阅读位置、页边界和章节映射却要在重排之后继续准确。',
  ].join('\n');
  return plain('长篇测试', text);
}

Map<String, dynamic> _style({double size = 19, double margin = 24}) => {
  'size': size,
  'height': 1.68,
  'word': 0,
  'letter': 0,
  'margin': margin,
  'paper': 0,
};

Future<app.Layout> _build(
  Book book, {
  Size size = const Size(390, 844),
  Map<String, dynamic>? style,
}) async {
  final layout = app.Layout(book, size, style ?? _style());
  await layout.build(() => true);
  expect(layout.complete, isTrue);
  return layout;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('分页几何与章节映射', () {
    test('页起点严格递增、覆盖正文并保持首尾边界', () async {
      final book = _longBook();
      final layout = await _build(book);
      expect(layout.pages.length, greaterThan(5));
      expect(layout.starts.length, layout.pages.length);
      expect(layout.starts.first, 0);
      for (var i = 1; i < layout.starts.length; i++) {
        expect(layout.starts[i], greaterThan(layout.starts[i - 1]));
        expect(layout.starts[i], lessThan(book.length));
      }
      expect(layout.pages.every((page) => page.isNotEmpty), isTrue);
      for (var i = 0; i < layout.starts.length; i++) {
        expect(book.pageAt(layout.starts, layout.starts[i]), i);
        expect(layout.isSealed(i), isTrue);
      }
      expect(book.pageAt(layout.starts, 0), 0);
      expect(book.pageAt(layout.starts, book.length - 1), layout.pages.length - 1);
      expect(book.pageAt(layout.starts, book.length), layout.pages.length - 1);
      expect(layout.pageLabel(0), '1 / ${layout.pages.length}');
      expect(layout.pageLabel(layout.pages.length - 1), '${layout.pages.length} / ${layout.pages.length}');
      expect(layout.exactFolioAt(0), '1');
    });

    test('字号增大或屏幕变窄重排后页数增加但内容边界不丢失', () async {
      final book = _longBook();
      final normal = await _build(book);
      final large = await _build(book, style: _style(size: 28));
      final narrow = await _build(book, size: const Size(320, 640));
      expect(large.pages.length, greaterThan(normal.pages.length));
      expect(narrow.pages.length, greaterThan(normal.pages.length));
      for (final layout in [large, narrow]) {
        expect(layout.starts.first, 0);
        expect(layout.starts.last, lessThan(book.length));
        expect(book.pageAt(layout.starts, book.length - 1), layout.pages.length - 1);
        expect(layout.starts.toSet().length, layout.starts.length);
      }
    });

    test('章节起点强制另起一页并映射到对应块', () async {
      final book = _longBook();
      final second = book.blocks.indexWhere((b) => b.text == '第二章 转折');
      final third = book.blocks.indexWhere((b) => b.text == '第三章 收束');
      expect(second, greaterThan(0));
      expect(third, greaterThan(second));
      book.chapterStarts.addAll([0, book.blocks[second].start, book.blocks[third].start]);
      final layout = await _build(book);
      for (final block in [second, third]) {
        expect(layout.starts, contains(book.blocks[block].start));
        expect(app.Layout.chapterBlockAt(book, book.blocks[block].start), block);
      }
      expect(app.Layout.chapterBlockAt(book, 1), 0);
      expect(layout.canShowOffset(book.blocks[third].start), isTrue);
      expect(layout.exactFolioAt(book.blocks[third].start), isNotNull);
    });

    test('极窄或大边距视口仍生成至少一页且不越界', () async {
      final book = plain('短', '只有一行正文');
      for (final size in [const Size(120, 160), const Size(320, 480)]) {
        final layout = await _build(book, size: size, style: _style(margin: 46));
        expect(layout.pages.length, greaterThanOrEqualTo(1));
        expect(layout.starts.first, 0);
        expect(layout.canShowOffset(0), isTrue);
      }
    });
  });

  group('精确布局索引与页码检查点', () {
    test('精确布局索引往返恢复页起点、页对象与页码', () async {
      final book = _longBook(paragraphs: 35);
      final source = await _build(book);
      final bytes = app.ExactLayoutIndex.encode(source);
      expect(bytes, isNotNull);
      final restored = app.Layout(book, const Size(390, 844), _style());
      expect(app.ExactLayoutIndex.install(restored, bytes!), isTrue);
      expect(restored.complete, isTrue);
      expect(restored.starts, source.starts);
      expect(restored.pages.length, source.pages.length);
      expect(restored.pageLabel(3), source.pageLabel(3));
      for (var i = 0; i < source.starts.length; i++) {
        expect(book.pageAt(restored.starts, source.starts[i]), i);
      }
      // 已完成的布局禁止再次安装，避免静默替换分页结果。
      expect(app.ExactLayoutIndex.install(restored, bytes), isFalse);
    });

    test('损坏、截断或越界的精确布局索引被拒绝', () async {
      final book = _longBook(paragraphs: 20);
      final source = await _build(book);
      final bytes = app.ExactLayoutIndex.encode(source)!;
      app.Layout fresh() => app.Layout(book, const Size(390, 844), _style());

      expect(app.ExactLayoutIndex.install(fresh(), Uint8List(0)), isFalse);
      expect(
        app.ExactLayoutIndex.install(fresh(), Uint8List.sublistView(bytes, 0, 19)),
        isFalse,
      );
      final badVersion = Uint8List.fromList(bytes)..[0] = 99;
      expect(app.ExactLayoutIndex.install(fresh(), badVersion), isFalse);
      final badLength = Uint8List.fromList(bytes);
      ByteData.sublistView(badLength).setUint32(8, book.length + 1);
      expect(app.ExactLayoutIndex.install(fresh(), badLength), isFalse);
      final badCount = Uint8List.fromList(bytes);
      ByteData.sublistView(badCount).setUint32(4, 0);
      expect(app.ExactLayoutIndex.install(fresh(), badCount), isFalse);
      final badBlock = Uint8List.fromList(bytes);
      final firstPageStart = 12 + source.pages.length * 8;
      ByteData.sublistView(badBlock).setUint32(firstPageStart, 0xffffffff);
      expect(app.ExactLayoutIndex.install(fresh(), badBlock), isFalse);
      // 失败的安装不得留下半成品布局。
      final untouched = fresh();
      expect(app.ExactLayoutIndex.install(untouched, badBlock), isFalse);
      expect(untouched.complete, isFalse);
      expect(untouched.starts, [0]);
    });

    test('页码计数检查点可恢复并校验损坏输入', () async {
      final book = _longBook(paragraphs: 25);
      final folios = app.Layout.folios(
        book,
        const Size(390, 844),
        _style(),
      );
      await folios.build(() => true);
      final checkpoint = folios.folioCheckpoint();
      expect(checkpoint, isNotNull);
      expect(checkpoint!.validFor(book), isTrue);
      final bytes = checkpoint.encode()!;
      final decoded = app.FolioCheckpoint.decode(bytes, book.length);
      expect(decoded, isNotNull);
      expect(decoded!.validFor(book), isTrue);
      expect(decoded.block, checkpoint.block);
      expect(decoded.nextOffset, checkpoint.nextOffset);
      expect(decoded.y, checkpoint.y);
      expect(decoded.hasContent, checkpoint.hasContent);
      expect(decoded.starts, checkpoint.starts);
      final resumed = app.Layout.folios(
        book,
        const Size(390, 844),
        _style(),
        checkpoint: decoded,
      );
      await resumed.build(() => true);
      final continued = resumed.folioCheckpoint();
      expect(continued, isNotNull);
      expect(continued!.nextOffset, greaterThanOrEqualTo(decoded.nextOffset));
      expect(continued.validFor(book), isTrue);

      expect(app.FolioCheckpoint.decode(null, book.length), isNull);
      expect(app.FolioCheckpoint.decode(Uint8List(8), book.length), isNull);
      expect(app.FolioCheckpoint.decode(bytes, book.length + 1), isNull);
      final badVersion = Uint8List.fromList(bytes);
      ByteData.sublistView(badVersion).setUint32(0, 99);
      expect(app.FolioCheckpoint.decode(badVersion, book.length), isNull);
      final badY = Uint8List.fromList(bytes);
      ByteData.sublistView(badY).setFloat64(16, double.nan);
      expect(app.FolioCheckpoint.decode(badY, book.length), isNull);
      final badContent = Uint8List.fromList(bytes);
      ByteData.sublistView(badContent).setUint32(24, 2);
      expect(app.FolioCheckpoint.decode(badContent, book.length), isNull);
      final badOffset = Uint8List.fromList(bytes);
      ByteData.sublistView(badOffset).setUint32(28, book.length + 1);
      expect(app.FolioCheckpoint.decode(badOffset, book.length), isNull);
      final badStarts = Uint8List(bytes.length + 4)..setRange(0, bytes.length, bytes);
      ByteData.sublistView(badStarts).setUint32(bytes.length, 0);
      expect(app.FolioCheckpoint.decode(badStarts, book.length), isNull);
    });
  });

  group('章节缓存与失效', () {
    test('缓存命中、并发合并、LRU 与权重淘汰', () async {
      var calls = 0;
      Future<String?> loader(String key) async {
        calls++;
        return key * 3;
      }

      final store = SectionStore<String, String>(
        weight: (value) => value.length,
        cacheable: (_) => true,
        maxEntries: 2,
        maxWeight: 100,
      );
      expect(await store.load('a', () => loader('a')), 'aaa');
      expect(await store.load('a', () => loader('a')), 'aaa');
      expect(calls, 1);
      expect(store.cachedEntries, 1);
      expect(store.cachedWeight, 3);

      final gate = Completer<String?>();
      var coalesced = 0;
      final first = store.load('b', () {
        coalesced++;
        return gate.future;
      });
      final second = store.load('b', () {
        coalesced++;
        return Future.value('unused');
      });
      expect(coalesced, 1);
      gate.complete('b');
      expect(await first, 'b');
      expect(await second, 'b');
      expect(await store.load('c', () => Future.value('c')), 'c');
      // entries=2 触发淘汰最久未使用的 a；b 刚被访问仍保留。
      expect(store.cachedEntries, 2);
      expect(await store.load('a', () => Future.value('a2')), 'a2');
      expect(store.cachedEntries, 2);
    });

    test('权重超限时淘汰旧项，不可缓存项不入缓存', () async {
      final store = SectionStore<String, int>(
        weight: (value) => value,
        cacheable: (key) => key != 'nocache',
        maxWeight: 5,
      );
      expect(await store.load('a', () => Future.value(3)), 3);
      expect(await store.load('b', () => Future.value(2)), 2);
      expect(await store.load('c', () => Future.value(1)), 1);
      expect(store.cachedWeight, lessThanOrEqualTo(5));
      expect(store.cachedEntries, 2);
      expect(await store.load('nocache', () => Future.value(4)), 4);
      expect(store.cachedEntries, 2);
      // 单项超过 maxWeight 不缓存但结果仍返回。
      expect(await store.load('huge', () => Future.value(9)), 9);
      expect(store.cachedEntries, 2);
    });

    test('等待队列上限淘汰最旧请求，invalidate 取消等待并阻止运行结果发布', () async {
      final store = SectionStore<String, String>(
        weight: (_) => 1,
        cacheable: (_) => true,
        maxActive: 1,
        maxPending: 1,
      );
      final running = Completer<String?>();
      final a = store.load('a', () => running.future);
      final b = store.load('b', () => Future.value('b'));
      final c = store.load('c', () => Future.value('c'));
      expect(await b, isNull);
      running.complete('a');
      expect(await a, 'a');
      expect(await c, 'c');

      final running2 = Completer<String?>();
      final d = store.load('d', () => running2.future);
      final e = store.load('e', () => Future.value('e'));
      store.invalidate((key) => key == 'e');
      expect(await e, isNull);
      store.invalidate((key) => key == 'd');
      running2.complete('late');
      expect(await d, isNull);
      expect(store.cachedEntries, 2);
      expect(await store.load('d', () => Future.value('fresh')), 'fresh');
    });

    test('加载异常向调用方传播且不污染缓存或运行计数', () async {
      final store = SectionStore<String, String>(
        weight: (_) => 1,
        cacheable: (_) => true,
      );
      await expectLater(
        store.load('bad', () => Future.error(StateError('load failed'))),
        throwsStateError,
      );
      expect(store.cachedEntries, 0);
      expect(store.running, 0);
      expect(store.pending, 0);
      expect(await store.load('bad', () => Future.value('ok')), 'ok');
    });
  });

  group('性能架构与排版回归', () {
    test('完整布局索引仅调度编码一次，已保存/已缓存/取消重试状态正确流转', () async {
      final tmp = await Directory.systemTemp.createTemp('leaf-exact-sched-');
      final oldRoot = app.perfCacheHome;
      final id = 'a' * 64;
      try {
        app.root = tmp.path;
        app.perfCacheHome = tmp.path;
        app.perfTypographyRevision = 'test-sched';
        await File('${tmp.path}/$id').writeAsString('source-v1');

        final book = _longBook(paragraphs: 12);
        final layout = app.Layout(book, const Size(390, 844), _style());
        await layout.build(() => true);
        expect(layout.debugExactLayoutState, 'unscheduled');

        // 1. 取消场景可安全重试
        app.debugScheduleExactLayoutForTest(id, layout, () => false);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await app.debugCacheWriteIdle;
        expect(layout.debugExactLayoutState, 'cancelled');
        expect(layout.debugExactLayoutEncodeCount, 0);

        // 2. 正常调度只编码并落盘一次，连续重复触发不重复编码
        app.debugScheduleExactLayoutForTest(id, layout, () => true);
        app.debugScheduleExactLayoutForTest(id, layout, () => true);
        app.debugScheduleExactLayoutForTest(id, layout, () => true);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await app.debugCacheWriteIdle;
        expect(layout.debugExactLayoutState, 'saved');
        expect(layout.debugExactLayoutEncodeCount, 1);

        // 模拟连续翻页后再次触发调度：不得重新编码
        for (var turn = 0; turn < 10; turn++) {
          app.debugScheduleExactLayoutForTest(id, layout, () => true);
        }
        await Future<void>.delayed(const Duration(milliseconds: 30));
        await app.debugCacheWriteIdle;
        expect(layout.debugExactLayoutEncodeCount, 1);

        // 3. 同一份磁盘缓存已存在时，新 Layout 识别为 cached 且不再编码
        final layout2 = app.Layout(book, const Size(390, 844), _style());
        await layout2.build(() => true);
        app.debugScheduleExactLayoutForTest(id, layout2, () => true);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await app.debugCacheWriteIdle;
        expect(layout2.debugExactLayoutState, 'cached');
        expect(layout2.debugExactLayoutEncodeCount, 0);
      } finally {
        app.perfCacheHome = oldRoot;
        await tmp.delete(recursive: true);
      }
    });

    test('ExactLayoutIndex.loadFromDisk 区分缺失/损坏/有效，并原子恢复几何与滚动高度', () async {
      final tmp = await Directory.systemTemp.createTemp('leaf-exact-load-');
      try {
        final book = _longBook(paragraphs: 16);
        final source = app.Layout(book, const Size(390, 844), _style());
        await source.build(() => true);
        final bytes = app.ExactLayoutIndex.encode(source)!;

        // 1. 缺失文件
        final missingPath = '${tmp.path}/missing.cache';
        final lMissing = app.Layout(book, const Size(390, 844), _style());
        expect(
          await app.ExactLayoutIndex.loadFromDisk(lMissing, missingPath, () => true),
          app.ExactLayoutLoadStatus.missing,
        );
        expect(lMissing.complete, isFalse);

        // 2. 损坏文件
        final corruptPath = '${tmp.path}/corrupt.cache';
        await File(corruptPath).writeAsBytes(Uint8List.fromList([1, 2, 3, 4]));
        final lCorrupt = app.Layout(book, const Size(390, 844), _style());
        expect(
          await app.ExactLayoutIndex.loadFromDisk(lCorrupt, corruptPath, () => true),
          app.ExactLayoutLoadStatus.corrupt,
        );
        expect(lCorrupt.complete, isFalse);

        // 3. 有效缓存：与原排版几何、滚动总高度完全一致
        final validPath = '${tmp.path}/valid.cache';
        app.PerformanceCacheEnvelope.store(validPath, bytes);
        final restored = app.Layout(book, const Size(390, 844), _style());
        expect(
          await app.ExactLayoutIndex.loadFromDisk(restored, validPath, () => true),
          app.ExactLayoutLoadStatus.valid,
        );
        expect(restored.complete, isTrue);
        expect(restored.starts, source.starts);
        expect(restored.pages.length, source.pages.length);
        expect(restored.stripTotal, closeTo(source.stripTotal, 1e-9));
        for (var i = 0; i < source.pages.length; i++) {
          expect(restored.stripStart(i), closeTo(source.stripStart(i), 1e-9));
          expect(restored.stripHeight(i), closeTo(source.stripHeight(i), 1e-9));
        }

        // 4. 异步过期请求不得覆盖目标布局
        final stale = app.Layout(book, const Size(390, 844), _style());
        expect(
          await app.ExactLayoutIndex.loadFromDisk(stale, validPath, () => false),
          app.ExactLayoutLoadStatus.missing,
        );
        expect(stale.complete, isFalse);
      } finally {
        await tmp.delete(recursive: true);
      }
    });

    test('大型图书与未缓存图书不滞留 parked Layout，小型缓存图书可正常复用并在淘汰/内存压力时释放', () async {
      app.releaseGlobalReadCaches();
      final smallA = _longBook(paragraphs: 6);
      final smallB = _longBook(paragraphs: 6);
      final smallC = _longBook(paragraphs: 6);
      final giant = Book('巨著')
        ..text = '甲'
        ..length = 2300000
        ..addBlock('甲');
      giant.length = 2300000;

      // 未加入 _opened 的大书不滞留
      final giantLayout = app.Layout(giant, const Size(390, 844), _style());
      app.parkReaderLayout(giantLayout);
      expect(
        identical(
          app.takeReaderLayout(giant, const Size(390, 844), _style()),
          giantLayout,
        ),
        isFalse,
      );

      // 小书在 _opened 中时可复用
      app.debugRememberBookForTest('id-a', smallA);
      final layoutA = app.Layout(smallA, const Size(390, 844), _style());
      await layoutA.build(() => true);
      app.parkReaderLayout(layoutA);
      final reused = app.takeReaderLayout(
        smallA,
        const Size(390, 844),
        _style(),
      );
      expect(identical(reused, layoutA), isTrue);

      // 再次停放后，若 _opened 淘汰 smallA，对应 parked Layout 同步释放
      app.parkReaderLayout(layoutA);
      app.debugRememberBookForTest('id-b', smallB);
      app.debugRememberBookForTest('id-c', smallC);
      expect(
        identical(
          app.takeReaderLayout(smallA, const Size(390, 844), _style()),
          layoutA,
        ),
        isFalse,
      );

      // 全局内存压力释放 parked Layout
      final layoutC = app.Layout(smallC, const Size(390, 844), _style());
      app.parkReaderLayout(layoutC);
      app.releaseGlobalReadCaches();
      expect(
        identical(
          app.takeReaderLayout(smallC, const Size(390, 844), _style()),
          layoutC,
        ),
        isFalse,
      );
    });

    test('PDF 大页数使用 O(1) 页序列与固定高度滚动几何', () async {
      final pdfBook = Book('大PDF')
        ..pdf = 5000
        ..length = 5000;
      const viewport = Size(400, 800);
      final layout = app.Layout(pdfBook, viewport, _style());
      expect(layout.complete, isTrue);
      expect(layout.starts, isA<IdentityIntList>());
      expect(layout.starts.length, 5000);
      expect(layout.pages.length, 5000);
      expect(layout.isSealed(0), isTrue);
      expect(layout.isSealed(4999), isTrue);
      expect(layout.isSealed(5000), isFalse);
      expect(pdfBook.pageAt(layout.starts, -1), 0);
      expect(pdfBook.pageAt(layout.starts, 0), 0);
      expect(pdfBook.pageAt(layout.starts, 2345), 2345);
      expect(pdfBook.pageAt(layout.starts, 99999), 4999);
      expect(layout.stripTotal, 5000 * 800.0);
      expect(layout.stripStart(1234), 1234 * 800.0);
      expect(layout.stripHeight(1234), 800.0);
      expect(layout.stripAt(0), 0);
      expect(layout.stripAt(1234 * 800.0 + 10), 1234);
      expect(layout.stripAt(4999 * 800.0 + 799.9), 4999);
      expect(layout.stripAt(99999999.0), 4999);
      layout.free(100);
    });

    test('长段落与复杂语料按需行边界查询与旧版逐行预计算结果完全一致', () async {
      // 构造包含超长段落、中英混排、标题副标题、全角缩进、空行、RTL/双向文本、emoji 代理对的复杂书稿
      final complexBook = Book('差分对照测试');
      complexBook.addBlock('第一章 复杂排版差分验证', level: 1);
      complexBook.addBlock('Subtitle — Mixed 副标题', role: 'subtitle');
      complexBook.addBlock(
        List.filled(
          45,
          '这是一段跨越许多页的中文长段落，包含标点符号、English words、数字 2026、以及表情符号 😀🚀 和扩展汉字 𠀀。',
        ).join(),
      );
      complexBook.addBlock('\u3000\u3000全角缩进段落测试：验证显式缩进抑制逻辑与旧算法 UTF-16 偏移完全一致。' * 8);
      complexBook.addBlock('مرحبا بالعالم Hello 世界 12345 — اختبار النص ثنائي الاتجاه ' * 12);
      complexBook.addBlock(
        '带富文本样式的段落，验证混合加粗斜体与内联边界完全一致。' * 10,
        runs: const [
          InlineRun(0, 12, bold: true),
          InlineRun(12, 24, italic: true),
          InlineRun(24, 36, underline: true),
        ],
      );
      complexBook.finish();

      for (final indentSetting in [-1, 0, 2]) {
        final style = {..._style(), 'indent': indentSetting};
        const viewport = Size(360, 640);
        final actual = app.Layout(complexBook, viewport, Map.of(style));
        await actual.build(() => true);

        // 使用与旧版完全相同的逐行预计算逻辑对照每一页与每一个 Piece
        final refStarts = <int>[0];
        final refPages = <List<(Block, double, double, double, int, int)>>[[]];
        double y = 46;
        final limit = viewport.height - 48;
        var hasContent = false;
        void advance(int p) {
          if (hasContent) {
            refPages.add([]);
            refStarts.add(p);
          }
          y = 46;
          hasContent = false;
        }

        final refHelper = app.Layout(complexBook, viewport, Map.of(style));
        for (var idx = 0; idx < complexBook.blocks.length; idx++) {
          final b = complexBook.blocks[idx];
          if (complexBook.chapterStarts.contains(b.start) && hasContent) {
            advance(b.start);
          }
          final tp = refHelper.painter(b);
          final lines = tp.computeLineMetrics();
          final heading = b.level > 0;
          final next = idx + 1 < complexBook.blocks.length
              ? complexBook.blocks[idx + 1]
              : null;
          final hasSubtitle = heading && next?.role == 'subtitle';
          final gap = hasSubtitle
              ? refHelper.font * .18
              : b.role == 'subtitle'
              ? refHelper.font * .85
              : heading
              ? refHelper.font * .72
              : refHelper.font * .42;
          final totalHeight = tp.height;
          double boundary(int n) => n == 0
              ? 0
              : n == lines.length
              ? totalHeight
              : lines[n].baseline - lines[n].ascent;
          final canSplit = heading || y + totalHeight > limit + .001;
          List<int>? offsets;
          if (canSplit && lines.length > 1) {
            final hidden = refHelper.prefix(b);
            offsets = List<int>.filled(lines.length + 1, 0);
            offsets.last = b.text.length;
            for (var i = 1; i < lines.length; i++) {
              final line = lines[i];
              final probe = Offset(
                line.left + max(.25, line.width * .5),
                line.baseline + (line.descent - line.ascent) / 2,
              );
              offsets[i] =
                  (tp.getLineBoundary(tp.getPositionForOffset(probe)).start -
                          hidden)
                      .clamp(offsets[i - 1], b.text.length);
            }
          }
          tp.dispose();
          if (heading) {
            final lead = refHelper.font * (style['height'] as double);
            var keep = 10 + totalHeight + gap + lead * 2;
            if (hasSubtitle) {
              final subTp = refHelper.painter(next!);
              keep += subTp.height + refHelper.font * .85;
              subTp.dispose();
            }
            if (y + keep > limit && hasContent) advance(b.start);
            if (y + totalHeight + gap + lead * 2 + 16 <= limit) {
              y += !hasContent ? 8 : 10;
            }
          }
          var from = 0;
          for (var j = 0; j < lines.length;) {
            final off = boundary(j);
            var last = j;
            while (last < lines.length &&
                y + boundary(last + 1) - off <= limit + .001) {
              last++;
            }
            if (last == j && !hasContent) last++;
            final taken = last - j, left = lines.length - last;
            if (hasContent &&
                (taken == 0 ||
                    (left > 0 && taken == 1) ||
                    (left == 1 &&
                        taken == 2 &&
                        totalHeight - off <= limit - 46))) {
              advance(b.start + from);
              continue;
            }
            if (left == 1 && taken >= 3) last--;
            final h = boundary(last) - off;
            final end = last == lines.length ? b.text.length : offsets![last];
            refPages.last.add((b, y, off, h, b.start + from, b.start + end));
            hasContent = true;
            from = end;
            y += h;
            j = last;
            if (j < lines.length) advance(b.start + from);
          }
          y += gap;
        }

        expect(actual.starts, refStarts);
        expect(actual.pages.length, refPages.length);
        for (var p = 0; p < refPages.length; p++) {
          expect(actual.pages[p].length, refPages[p].length);
          for (var k = 0; k < refPages[p].length; k++) {
            final got = actual.pages[p][k];
            final want = refPages[p][k];
            expect(identical(got.block, want.$1), isTrue);
            expect(got.top, want.$2);
            expect(got.skip, want.$3);
            expect(got.height, want.$4);
            expect(got.a, want.$5);
            expect(got.b, want.$6);
          }
        }
      }
    });
  });
}
