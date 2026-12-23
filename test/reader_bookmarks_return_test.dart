import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leaf/annotation_anchor.dart';
import 'package:leaf/annotation_index.dart';
import 'package:leaf/engine.dart';
import 'package:leaf/main.dart' as app;

const _id = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

class _ReaderFixture {
  late final Directory tmp;
  late final Book book;
  late final RowData record;
  final Map<String, dynamic> db = {
    'version': 1,
    'books': <String, dynamic>{},
    'events': <dynamic>[],
    'settings': <String, dynamic>{},
  };

  void attach(
    WidgetTester t,
    String text, {
    String title = '万历十五年',
    Book? custom,
    int pos = 0,
    List<dynamic> marks = const [],
  }) {
    tmp = Directory.systemTemp.createTempSync('leaf-reader-bookmark-');
    book = custom ?? plain(title, text);
    record = <String, dynamic>{
      'id': _id,
      'title': title,
      'type': 'txt',
      'length': book.length,
      'pos': pos,
      'marks': List<dynamic>.of(marks),
      'bookmarks': <dynamic>[],
      'progress': 0.0,
    };
    db['books'] = <String, dynamic>{_id: record};
    app.root = tmp.path;
    app.db = db;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(app.bridge, (call) async {
      switch (call.method) {
        case 'readerChrome':
        case 'performanceHome':
        case 'systemAppearance':
          return null;
        case 'save':
          return true;
        default:
          return null;
      }
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(app.bridge, null);
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
  }

  Map<String, dynamic> get disk =>
      jsonDecode(File('${tmp.path}/state').readAsStringSync())
          as Map<String, dynamic>;

  List bookmarksOnDisk() =>
      (disk['books'][_id]['bookmarks'] as List?) ?? const [];

  Widget reader({
    double width = 390,
    double height = 844,
    double scale = 1,
    Brightness brightness = Brightness.light,
    Map<String, dynamic>? settings,
    int? startAt,
    bool disableAnimations = true,
  }) {
    db['settings'] = <String, dynamic>{'paper': 0, 'margin': 24, ...?settings};
    return CupertinoApp(
      theme: CupertinoThemeData(brightness: brightness),
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalCupertinoLocalizations.delegates,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: disableAnimations,
          textScaler: TextScaler.linear(scale),
        ),
        child: RepaintBoundary(
          key: const ValueKey('reader-screen'),
          child: child,
        ),
      ),
      home: app.Reader(_id, book, startAt: startAt),
    );
  }

  Future<void> show(
    WidgetTester t, {
    double width = 390,
    double height = 844,
    double scale = 1,
    Brightness brightness = Brightness.light,
    Map<String, dynamic>? settings,
    int? startAt,
    bool disableAnimations = true,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, height);
    addTearDown(() {
      t.view.resetDevicePixelRatio();
      t.view.resetPhysicalSize();
    });
    await t.pumpWidget(
      reader(
        width: width,
        height: height,
        scale: scale,
        brightness: brightness,
        settings: settings,
        startAt: startAt,
        disableAnimations: disableAnimations,
      ),
    );
    await t.pumpAndSettle();
  }
}

app.Turn turnPainter(WidgetTester t) => t
    .widgetList<CustomPaint>(
      find.byWidgetPredicate((w) => w is CustomPaint && w.painter is app.Turn),
    )
    .map((w) => w.painter! as app.Turn)
    .last;

String longText({int paragraphs = 120}) => List.generate(
  paragraphs,
  (i) => '公元1587年，在中国为明万历十五年，论干支则为丁亥，属猪。$i',
).join('\n');

bool _lightInk(int r, int g, int b) => b > r + 35 && b > g + 20;
bool _darkInk(int r, int g, int b) => b > r + 35 && g > r + 20;

Future<({int count, int maxX, int minX, int maxY})> inkBox(
  WidgetTester t,
  ui.Image image, {
  required bool dark,
  Rect? area,
}) async {
  late ({int count, int maxX, int minX, int maxY}) result;
  await t.runAsync(() async {
    final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    var count = 0, maxX = -1, minX = 1 << 30, maxY = -1;
    final x0 = area?.left.round() ?? 0;
    final x1 = area?.right.round() ?? image.width;
    final y0 = area?.top.round() ?? 0;
    final y1 = area?.bottom.round() ?? image.height;
    for (var y = y0; y < y1 && y < image.height; y++) {
      for (var x = x0; x < x1 && x < image.width; x++) {
        final at = (y * image.width + x) * 4;
        final r = data.getUint8(at);
        final g = data.getUint8(at + 1);
        final b = data.getUint8(at + 2);
        if (dark ? _darkInk(r, g, b) : _lightInk(r, g, b)) {
          count++;
          if (x > maxX) maxX = x;
          if (x < minX) minX = x;
          if (y > maxY) maxY = y;
        }
      }
    }
    result = (count: count, maxX: maxX, minX: minX, maxY: maxY);
  });
  return result;
}

ui.Picture plainPicture(Color color, Size size) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(Offset.zero & size, Paint()..color = color);
  return recorder.endRecording();
}

Future<void> _persistState(WidgetTester t) async {
  await t.runAsync(() async {
    expect(app.persist(), isTrue);
  });
  await t.pumpAndSettle();
}

Future<void> _waitLayoutComplete(WidgetTester t, dynamic reader) async {
  for (var i = 0; i < 100; i++) {
    final layout = reader.layout as app.Layout?;
    if (layout != null && layout.complete) return;
    await t.pump(const Duration(milliseconds: 50));
  }
  fail('reader layout did not complete');
}

Future<ui.Image> rasterize(WidgetTester t, app.Turn turn, Size size) async {
  late ui.Image image;
  await t.runAsync(() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    turn.paint(canvas, size);
    final picture = recorder.endRecording();
    image = await picture.toImage(size.width.round(), size.height.round());
    picture.dispose();
  });
  return image;
}

void main() {
  testWidgets('bookmark pull toggles add, remove and add again', (t) async {
    final f = _ReaderFixture()..attach(t, longText());
    await f.show(t);
    expect(turnPainter(t).currentBookmark, isFalse);
    expect(find.byKey(const ValueKey('bookmark-result')), findsNothing);

    Future<void> pull(double dy) async {
      final gesture = await t.startGesture(const Offset(195, 520));
      await gesture.moveBy(Offset(0, dy));
      await t.pump(const Duration(milliseconds: 16));
      await gesture.up();
      await t.pumpAndSettle();
    }

    await pull(100);
    expect(f.bookmarksOnDisk(), hasLength(1));
    expect(turnPainter(t).currentBookmark, isTrue);
    expect(find.byKey(const ValueKey('bookmark-result')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('bookmark-confirmation-icon')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('bookmark-result')),
        matching: find.byType(CustomPaint),
      ),
      findsNothing,
      reason: 'The saved glyph is painted by the paper, not screen chrome.',
    );

    // Short and retreating pulls leave the saved ribbon in place.
    await pull(30);
    expect(f.bookmarksOnDisk(), hasLength(1));
    final retreat = await t.startGesture(const Offset(195, 520));
    await retreat.moveBy(const Offset(0, 100));
    await t.pump(const Duration(milliseconds: 16));
    expect(turnPainter(t).bookmarkPreview, isNotNull);
    await retreat.moveBy(const Offset(0, -90));
    await retreat.up();
    await t.pumpAndSettle();
    expect(f.bookmarksOnDisk(), hasLength(1));
    expect(turnPainter(t).bookmarkPreview, isNull);

    final cancel = await t.startGesture(const Offset(195, 520));
    await cancel.moveBy(const Offset(0, 100));
    await t.pump(const Duration(milliseconds: 16));
    await cancel.cancel();
    await t.pumpAndSettle();
    expect(f.bookmarksOnDisk(), hasLength(1));
    expect(turnPainter(t).bookmarkPreview, isNull);

    // Horizontal movement and a non-qualifying jump in the up coordinate.
    final horizontal = await t.startGesture(const Offset(120, 420));
    await horizontal.moveBy(const Offset(120, 0));
    await horizontal.up();
    await t.pumpAndSettle();
    expect(f.bookmarksOnDisk(), hasLength(1));

    await pull(100);
    expect(f.bookmarksOnDisk(), isEmpty);
    expect(turnPainter(t).currentBookmark, isFalse);
    expect(find.byKey(const ValueKey('bookmark-result')), findsNothing);
    expect(turnPainter(t).bookmarkPreview, isNull);

    await pull(100);
    expect(f.bookmarksOnDisk(), hasLength(1));
    expect(turnPainter(t).currentBookmark, isTrue);
  });

  testWidgets('bookmark save failure rolls back and restores the page', (
    t,
  ) async {
    final f = _ReaderFixture()..attach(t, longText());
    await f.show(t);
    Directory('${f.tmp.path}/state.new').createSync();
    final gesture = await t.startGesture(const Offset(195, 520));
    await gesture.moveBy(const Offset(0, 100));
    await t.pump(const Duration(milliseconds: 16));
    expect(turnPainter(t).bookmarkPreview, isNotNull);
    await gesture.up();
    await t.pumpAndSettle();
    expect(f.record['bookmarks'], isEmpty);
    expect(turnPainter(t).currentBookmark, isFalse);
    expect(turnPainter(t).bookmarkPreview, isNull);
    expect(find.textContaining('书签保存失败'), findsOneWidget);
    await t.tap(find.text('好'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('bookmark-result')), findsNothing);
  });

  testWidgets('annotation peek shows a quiet footer return and restores', (
    t,
  ) async {
    final f = _ReaderFixture()..attach(t, longText(), pos: 0);
    await f.show(t, startAt: 700);
    expect(find.text('回到阅读处'), findsOneWidget);
    expect(find.byKey(const ValueKey('reader-return-footer')), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.arrow_uturn_left), findsNothing);
    final button = t.getRect(
      find.byKey(const ValueKey('reader-return-to-source')),
    );
    expect(button.right, closeTo(390 - 24, 1));
    expect(button.height, greaterThanOrEqualTo(44));
    expect(button.width, greaterThanOrEqualTo(44));
    final paragraph = t.renderObject<RenderParagraph>(find.text('回到阅读处'));
    final returnPainter = TextPainter(
      text: TextSpan(text: '回到阅读处', style: paragraph.text.style),
      textDirection: TextDirection.ltr,
    )..layout();
    final baseline =
        paragraph.localToGlobal(Offset.zero).dy +
        returnPainter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    returnPainter.dispose();
    final folioPainter = TextPainter(
      text: const TextSpan(
        text: '0',
        style: TextStyle(fontFamily: 'sans-serif', fontSize: 12),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final folioBaseline =
        844 -
        30 +
        folioPainter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    folioPainter.dispose();
    expect(baseline, closeTo(folioBaseline, 2));

    await t.tap(find.byKey(const ValueKey('reader-return-to-source')));
    await t.pumpAndSettle();
    expect(find.text('回到阅读处'), findsNothing);
    expect(find.byKey(const ValueKey('reader-return-footer')), findsNothing);
    expect(f.record['pos'], 0);
  });

  testWidgets('toolbar hosts one return entry and keeps its actions', (
    t,
  ) async {
    final f = _ReaderFixture()..attach(t, longText(), pos: 0);
    await f.show(t, startAt: 700);
    await t.tapAt(const Offset(195, 400));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('reader-return-toolbar')), findsOneWidget);
    expect(find.byKey(const ValueKey('reader-return-footer')), findsNothing);
    expect(
      find.byKey(const ValueKey('reader-return-to-source')),
      findsOneWidget,
    );
    expect(find.byIcon(CupertinoIcons.list_bullet), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.bookmark), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.search), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.textformat), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('reader-return-to-source')));
    await t.pumpAndSettle();
    expect(find.text('回到阅读处'), findsNothing);
    expect(find.text('目录'), findsNothing);
    expect(find.bySemanticsLabel('目录'), findsOneWidget);
  });

  testWidgets('return entry survives narrow, large-text and margin variants', (
    t,
  ) async {
    for (final variant in [
      (width: 320.0, scale: 1.0, margin: 24.0),
      (width: 360.0, scale: 2.0, margin: 14.0),
      (width: 320.0, scale: 2.0, margin: 46.0),
      (width: 430.0, scale: 1.0, margin: 46.0),
    ]) {
      final f = _ReaderFixture()..attach(t, longText(), pos: 0);
      await f.show(
        t,
        width: variant.width,
        scale: variant.scale,
        settings: {'margin': variant.margin},
        startAt: 700,
      );
      expect(
        find.byKey(const ValueKey('reader-return-to-source')),
        findsOneWidget,
        reason: '$variant',
      );
      final button = t.getRect(
        find.byKey(const ValueKey('reader-return-to-source')),
      );
      expect(button.right, closeTo(variant.width - variant.margin, 1));
      expect(button.height, greaterThanOrEqualTo(44));
      expect(button.width, greaterThanOrEqualTo(44));
      expect(find.bySemanticsLabel('回到阅读处'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('reader-return-to-source')));
      await t.pumpAndSettle();
      expect(find.text('回到阅读处'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
    }
  });

  testWidgets('link navigation stacks returns one level at a time', (t) async {
    final book = Book('链接之书');
    final link = BookLink(0, 5, '#later');
    book.addBlock('跳转链接后的正文内容');
    for (var i = 0; i < 80; i++) {
      book.addBlock('中间段落占用空间，保证目标内容位于后面的页面。$i');
    }
    final targetPos = book.length;
    book.addBlock('跳转目标');
    for (var i = 0; i < 60; i++) {
      book.addBlock('目标后的正文内容继续保持可读。$i');
    }
    // Replace the links list on the first block with the resolved link.
    final first = book.blocks.first;
    final linked = Block(
      first.text,
      first.start,
      first.level,
      first.image,
      role: first.role,
      links: [link]
        ..forEach((l) => l.target = BookTarget('', 'later', targetPos)),
    );
    book.blocks[0] = linked;
    book.finish();
    final f = _ReaderFixture()..attach(t, '', custom: book, pos: 0);
    final layout = app.Layout(book, const Size(390, 844), {
      'paper': 0,
      'margin': 24,
    });
    await t.runAsync(() async {
      await layout.build(() => true);
      for (final piece in layout.pages[0]) {
        layout.preparePiecePainter(piece);
      }
    });
    final rect = layout.rects(0, link.start, link.end).first;
    await f.show(t);
    expect(find.text('返回跳转前'), findsNothing);
    await t.tapAt(rect.center);
    await t.pumpAndSettle();
    expect(find.text('返回跳转前'), findsOneWidget);
    expect(find.byKey(const ValueKey('reader-return-footer')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('reader-return-to-source')));
    await t.pumpAndSettle();
    expect(find.text('返回跳转前'), findsNothing);
  });

  testWidgets('Turn paints the ribbon on the paper and inside margins', (
    t,
  ) async {
    const size = Size(390, 844);
    const paper = Color(0xffffffff);
    final flat = plainPicture(paper, size);
    addTearDown(flat.dispose);
    for (final margin in [14.0, 24.0, 46.0]) {
      final turn = app.Turn(
        null,
        null,
        null,
        0,
        0,
        false,
        false,
        paper,
        flat: flat,
        currentBookmark: true,
        bookmarkMargin: margin,
      );
      final image = await rasterize(t, turn, size);
      final box = await inkBox(
        t,
        image,
        dark: false,
        area: const Rect.fromLTWH(280, 0, 110, 50),
      );
      image.dispose();
      expect(box.count, greaterThan(120), reason: 'margin $margin');
      expect(
        box.maxX,
        closeTo(390 - margin - 1, 1.5),
        reason: 'margin $margin',
      );
      expect(box.minX, greaterThanOrEqualTo(390 - margin - 13));
      expect(box.maxY, lessThan(40));
    }

    final darkPaper = const Color(0xff343435);
    final darkFlat = plainPicture(darkPaper, size);
    addTearDown(darkFlat.dispose);
    final darkTurn = app.Turn(
      null,
      null,
      null,
      0,
      0,
      false,
      false,
      darkPaper,
      flat: darkFlat,
      currentBookmark: true,
      bookmarkMargin: 24,
    );
    final darkImage = await rasterize(t, darkTurn, size);
    final darkBox = await inkBox(
      t,
      darkImage,
      dark: true,
      area: const Rect.fromLTWH(280, 0, 110, 50),
    );
    darkImage.dispose();
    expect(darkBox.count, greaterThan(120));
    expect(darkBox.maxX, closeTo(390 - 24 - 1, 1.5));

    // The other page's mark never appears on the current page.
    final unmarked = app.Turn(
      null,
      null,
      null,
      0,
      0,
      false,
      false,
      paper,
      flat: flat,
      flatOther: flat,
      currentBookmark: false,
      otherBookmark: true,
    );
    final unmarkedImage = await rasterize(t, unmarked, size);
    expect((await inkBox(t, unmarkedImage, dark: false)).count, 0);
    unmarkedImage.dispose();

    final turned = app.Turn(
      null,
      null,
      null,
      1,
      0,
      false,
      false,
      paper,
      flat: flat,
      flatOther: flat,
      currentBookmark: false,
      otherBookmark: true,
    );
    final turnedImage = await rasterize(t, turned, size);
    expect((await inkBox(t, turnedImage, dark: false)).count, greaterThan(120));
    turnedImage.dispose();
  });

  testWidgets('saved removal and unsaved add previews share one glyph', (
    t,
  ) async {
    final f = _ReaderFixture()..attach(t, longText());
    await f.show(t);
    const size = Size(390, 844);
    const paper = Color(0xffffffff);
    final flat = plainPicture(paper, size);
    addTearDown(flat.dispose);
    app.Turn page({required bool saved, required Object? preview}) => app.Turn(
      null,
      null,
      null,
      0,
      0,
      false,
      false,
      paper,
      flat: flat,
      currentBookmark: saved,
      bookmarkMargin: 24,
      bookmarkPreview: preview as dynamic,
    );
    double displacementOf(Object? preview) =>
        (preview as dynamic).displacement as double;
    bool armedOf(Object? preview) => (preview as dynamic).armed as bool;

    final gesture = await t.startGesture(const Offset(195, 520));
    await gesture.moveBy(const Offset(0, 40));
    await t.pump(const Duration(milliseconds: 16));
    final pulling = turnPainter(t);
    final addPreview = pulling.bookmarkPreview;
    expect(addPreview, isNotNull);
    expect(displacementOf(addPreview), greaterThan(0));
    expect(armedOf(addPreview), isFalse);
    final outlineTurn = page(saved: false, preview: addPreview);
    final outlineImage = await rasterize(t, outlineTurn, size);
    final outline = await inkBox(
      t,
      outlineImage,
      dark: false,
      area: const Rect.fromLTWH(280, 0, 110, 60),
    );
    outlineImage.dispose();
    expect(outline.count, greaterThan(20));

    await gesture.moveBy(const Offset(0, 40));
    await t.pump(const Duration(milliseconds: 16));
    final armedPreview = turnPainter(t).bookmarkPreview;
    expect(armedPreview, isNotNull);
    expect(armedOf(armedPreview), isTrue);
    expect(
      displacementOf(armedPreview),
      greaterThan(displacementOf(addPreview)),
    );

    final armedTurn = page(saved: false, preview: armedPreview);
    final armedImage = await rasterize(t, armedTurn, size);
    final armedOutline = await inkBox(
      t,
      armedImage,
      dark: false,
      area: const Rect.fromLTWH(280, 0, 110, 60),
    );
    armedImage.dispose();
    expect(armedOutline.count, greaterThan(outline.count));

    await gesture.up();
    await t.pumpAndSettle();
    expect(f.bookmarksOnDisk(), hasLength(1));

    // Saved pull: same single glyph fades from fill to outline while moving down.
    final remove = await t.startGesture(const Offset(195, 520));
    await remove.moveBy(const Offset(0, 100));
    await t.pump(const Duration(milliseconds: 16));
    final removal = turnPainter(t);
    final removePreview = removal.bookmarkPreview;
    expect(removal.currentBookmark, isTrue);
    expect(removePreview, isNotNull);
    expect(armedOf(removePreview), isTrue);
    final removeTurn = page(saved: true, preview: removePreview);
    final removeImage = await rasterize(t, removeTurn, size);
    final removeInk = await inkBox(
      t,
      removeImage,
      dark: false,
      area: const Rect.fromLTWH(280, 0, 110, 70),
    );
    removeImage.dispose();
    expect(removeInk.count, greaterThan(20));
    expect(removeInk.maxY, greaterThan(outline.maxY));

    await remove.up();
    await t.pumpAndSettle();
    expect(f.bookmarksOnDisk(), isEmpty);
    expect(turnPainter(t).bookmarkPreview, isNull);
  });

  testWidgets('curl textures embed the ribbon and invalidate after removal', (
    t,
  ) async {
    final f = _ReaderFixture()..attach(t, longText());
    await f.show(t, disableAnimations: false);
    for (var i = 0; i < 60 && turnPainter(t).shader == null; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(turnPainter(t).shader, isNotNull);
    final pull = await t.startGesture(const Offset(195, 520));
    await pull.moveBy(const Offset(0, 120));
    await t.pump(const Duration(milliseconds: 16));
    await pull.up();
    await t.pump(const Duration(milliseconds: 350));
    await t.pump(const Duration(milliseconds: 350));
    expect(f.bookmarksOnDisk(), hasLength(1));
    expect(turnPainter(t).currentBookmark, isTrue);

    Future<TestGesture> holdTurn() async {
      final gesture = await t.startGesture(const Offset(355, 390));
      await gesture.moveBy(const Offset(-30, 0));
      await t.pump(const Duration(milliseconds: 16));
      await gesture.moveBy(const Offset(-120, 0));
      for (var i = 0; i < 120; i++) {
        await t.pump(const Duration(milliseconds: 16));
        final p = turnPainter(t);
        if (!p.waiting &&
            p.current != null &&
            p.other != null &&
            p.p > 0.1 &&
            p.p < 0.9) {
          return gesture;
        }
      }
      fail('Turn did not settle into a held curl');
    }

    final forward = await holdTurn();
    final turn = turnPainter(t);
    expect(turn.p, inExclusiveRange(.1, .9));
    expect(turn.currentBookmark, isTrue);
    expect(turn.otherBookmark, isFalse);
    final marked = await inkBox(t, turn.current!, dark: false);
    final other = await inkBox(t, turn.other!, dark: false);
    expect(marked.count, greaterThan(120));
    expect(marked.maxX, closeTo(390 - 24 - 1, 1.5));
    expect(other.count, 0);
    await forward.cancel();
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(turnPainter(t).p, 0);
    expect(turnPainter(t).currentBookmark, isTrue);

    final remove = await t.startGesture(const Offset(195, 520));
    await remove.moveBy(const Offset(0, 120));
    await t.pump(const Duration(milliseconds: 16));
    await remove.up();
    await t.pump(const Duration(milliseconds: 350));
    await t.pump(const Duration(milliseconds: 350));
    expect(f.bookmarksOnDisk(), isEmpty);
    expect(turnPainter(t).currentBookmark, isFalse);

    final afterRemove = await holdTurn();
    final refreshed = turnPainter(t);
    expect(refreshed.currentBookmark, isFalse);
    expect(refreshed.otherBookmark, isFalse);
    final cleared = await inkBox(t, refreshed.current!, dark: false);
    expect(
      cleared.count,
      0,
      reason: 'A removed ribbon must not survive in a cached curl texture.',
    );
    await afterRemove.cancel();
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    await t.pumpAndSettle();
  });

  testWidgets('continuous mode toggles with two fingers and keeps scrolling', (
    t,
  ) async {
    final f = _ReaderFixture()..attach(t, longText());
    await f.show(t, settings: {'mode': 2});
    expect(find.byKey(const ValueKey('continuous-reader')), findsOneWidget);
    Future<void> twoFinger(double dy) async {
      final a = await t.startGesture(const Offset(130, 430), pointer: 31);
      final b = await t.startGesture(const Offset(250, 430), pointer: 32);
      await t.pump(const Duration(milliseconds: 16));
      await a.moveBy(Offset(0, dy));
      await b.moveBy(Offset(0, dy));
      await t.pump(const Duration(milliseconds: 16));
      await a.up();
      await b.up();
      await t.pumpAndSettle();
    }

    await twoFinger(110);
    expect(f.bookmarksOnDisk(), hasLength(1));
    expect(find.byKey(const ValueKey('bookmark-result')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('bookmark-result')),
        matching: find.byType(CustomPaint),
      ),
      findsOneWidget,
    );
    await twoFinger(110);
    expect(f.bookmarksOnDisk(), isEmpty);
    expect(find.byKey(const ValueKey('bookmark-result')), findsNothing);
  });

  testWidgets('same-page anchors all toggle while other pages keep theirs', (
    t,
  ) async {
    final f = _ReaderFixture()..attach(t, longText());
    final layout = app.Layout(f.book, const Size(390, 844), {
      'paper': 0,
      'margin': 24,
    });
    await t.runAsync(() => layout.build(() => true));
    expect(layout.starts.length, greaterThan(2));
    final first = app.ReaderBookmark.capture(
      f.book,
      _id,
      layout.starts.first,
      DateTime.utc(2026),
    )!;
    final samePage = app.ReaderBookmark.capture(
      f.book,
      _id,
      layout.starts.first + 2,
      DateTime.utc(2026),
    )!;
    final otherPage = app.ReaderBookmark.capture(
      f.book,
      _id,
      layout.starts[1],
      DateTime.utc(2026),
    )!;
    f.record['bookmarks'] = [first, samePage, otherPage];
    await f.show(t);
    expect(turnPainter(t).currentBookmark, isTrue);
    final gesture = await t.startGesture(const Offset(195, 520));
    await gesture.moveBy(const Offset(0, 120));
    await t.pump(const Duration(milliseconds: 16));
    await gesture.up();
    await t.pumpAndSettle();
    final rows = app.ReaderBookmark.rows(f.record);
    expect(rows, hasLength(1));
    expect(rows.single, same(otherPage));
    expect(turnPainter(t).currentBookmark, isFalse);
  });

  testWidgets('continuous return reserves footer space and restores it', (
    t,
  ) async {
    final f = _ReaderFixture()..attach(t, longText(), pos: 0);
    await f.show(t, settings: {'mode': 2}, startAt: 700);
    expect(find.text('回到阅读处'), findsOneWidget);
    final view = find.byKey(const ValueKey('continuous-reader'));
    expect(view, findsOneWidget);
    expect(t.getRect(view).height, closeTo(844 - 44, 1));
    await t.tap(find.byKey(const ValueKey('reader-return-to-source')));
    await t.pumpAndSettle();
    expect(find.text('回到阅读处'), findsNothing);
    expect(f.record['pos'], 0);
    expect(t.getRect(view).height, closeTo(844, 1));
  });

  testWidgets('page turn persists reading position and reopening restores it', (
    t,
  ) async {
    final f = _ReaderFixture()..attach(t, longText(), pos: 0);
    await f.show(t);
    final reader = t.state(find.byType(app.Reader)) as dynamic;
    final layout = reader.layout as app.Layout;
    expect(layout.pages.length, greaterThan(3));
    await t.tapAt(const Offset(342, 420));
    await t.pumpAndSettle();
    expect(reader.page, 1);
    final savedPos = f.record['pos'] as int;
    expect(savedPos, layout.starts[1]);
    expect(app.readingStateWriter.pending, isTrue);
    await _persistState(t);
    expect(f.disk['books'][_id]['pos'], savedPos);

    await t.pumpWidget(const SizedBox());
    await t.pumpAndSettle();
    f.record['pos'] = f.disk['books'][_id]['pos'] as int;
    f.db['books'] = <String, dynamic>{_id: f.record};
    await f.show(t);
    final reopened = t.state(find.byType(app.Reader)) as dynamic;
    expect(reopened.page, 1);
    expect(reopened.m['pos'], savedPos);
  });

  testWidgets('first and last page boundaries clamp without overscroll', (
    t,
  ) async {
    final f = _ReaderFixture()..attach(t, longText(), pos: 0);
    await f.show(t);
    final reader = t.state(find.byType(app.Reader)) as dynamic;
    expect(reader.page, 0);
    await t.tapAt(const Offset(48, 420));
    await t.pumpAndSettle();
    expect(reader.page, 0);

    final last = (reader.layout as app.Layout).pages.length - 1;
    await t.pumpWidget(const SizedBox());
    await t.pumpAndSettle();
    await f.show(t, startAt: f.book.length - 1);
    final atEnd = t.state(find.byType(app.Reader)) as dynamic;
    expect(atEnd.page, last);
    await t.tapAt(const Offset(342, 420));
    await t.pumpAndSettle();
    expect(atEnd.page, last);
    await t.tapAt(const Offset(48, 420));
    await t.pumpAndSettle();
    expect(atEnd.page, last - 1);
  });

  testWidgets('rapid taps do not skip pages and cancelled drag restores state', (
    t,
  ) async {
    final f = _ReaderFixture()..attach(t, longText(), pos: 0);
    await f.show(t, disableAnimations: false);
    final reader = t.state(find.byType(app.Reader)) as dynamic;
    await t.tapAt(const Offset(342, 420));
    await t.pump(const Duration(milliseconds: 16));
    // 翻页动画尚未结束时重复点击必须被忽略，不能一次跳过两页。
    await t.tapAt(const Offset(342, 420));
    await t.pumpAndSettle();
    expect(reader.page, 1);

    final page = reader.page as int;
    final offset = reader.m['pos'] as int;
    final drag = await t.startGesture(const Offset(320, 420));
    await drag.moveBy(const Offset(-120, 0));
    await t.pump(const Duration(milliseconds: 16));
    expect(turnPainter(t).p, isNot(closeTo(1, 1e-6)));
    await drag.cancel();
    await t.pumpAndSettle();
    expect(reader.page, page);
    expect(reader.m['pos'], offset);
    expect(reader.phase, app.Motion.idle);
    expect(reader.error, isNull);
  });

  testWidgets('screen resize reflows and preserves the same text offset', (
    t,
  ) async {
    final f = _ReaderFixture()..attach(t, longText(paragraphs: 160), pos: 0);
    await f.show(t);
    final reader = t.state(find.byType(app.Reader)) as dynamic;
    await _waitLayoutComplete(t, reader);
    final before = reader.layout as app.Layout;
    await t.tapAt(const Offset(342, 420));
    await t.pumpAndSettle();
    await t.tapAt(const Offset(342, 420));
    await t.pumpAndSettle();
    final offset = reader.m['pos'] as int;
    expect(offset, greaterThan(0));

    t.view.physicalSize = const Size(320, 640);
    await t.pump();
    await t.pumpAndSettle();
    await _waitLayoutComplete(t, reader);
    final after = reader.layout as app.Layout;
    expect(after.size, const Size(320, 640));
    expect(after.complete, isTrue);
    expect(after.pages.length, greaterThan(before.pages.length));
    expect(reader.m['pos'], offset);
    expect(reader.page, f.book.pageAt(after.starts, offset));
    expect(t.takeException(), isNull);
  });

  testWidgets('annotation survives reflow and reopening at its text anchor', (
    t,
  ) async {
    const anchor = '唯一标记句子用于验证重排后的高亮锚点。';
    final body = List.generate(
      150,
      (i) => '第$i段 阅读器需要在字号变化、屏幕变化与重新打开之后，仍然保持批注锚点准确。',
    ).join('\n');
    final text = '${body.substring(0, body.length ~/ 2)}\n$anchor\n${body.substring(body.length ~/ 2)}';
    final at = text.indexOf(anchor);
    final mark = <String, dynamic>{
      'a': at,
      'b': at + anchor.length,
      'q': anchor,
      'color': 2,
      'note': '我的笔记',
      'day': '2026-12-21',
      'left': text.substring(at - 10, at),
      'right': text.substring(at + anchor.length, at + anchor.length + 10),
    };
    final f = _ReaderFixture()
      ..attach(t, text, pos: at, marks: <dynamic>[mark]);
    await f.show(t);
    final reader = t.state(find.byType(app.Reader)) as dynamic;
    expect(verifiedAnnotationOffset(f.book.text, reader.marks.single), at);
    expect(AnnotationIndex(reader.marks).overlap(at, at + 1, text), [mark]);
    await _waitLayoutComplete(t, reader);
    final oldPages = (reader.layout as app.Layout).pages.length;

    // 屏幕变窄触发整书重排；批注仍按原文偏移验证，不绑定旧页号。
    t.view.physicalSize = const Size(320, 640);
    await t.pump();
    await t.pumpAndSettle();
    await _waitLayoutComplete(t, reader);
    final reflowed = reader.layout as app.Layout;
    expect(reflowed.size, const Size(320, 640));
    expect(reflowed.pages.length, greaterThan(oldPages));
    expect(reader.m['pos'], at);
    expect(verifiedAnnotationOffset(f.book.text, reader.marks.single), at);
    expect(AnnotationIndex(reader.marks).overlap(at, at + 1, text), [mark]);

    await _persistState(t);
    await t.pumpWidget(const SizedBox());
    await t.pumpAndSettle();
    final saved = f.disk['books'][_id];
    f.record['pos'] = saved['pos'] as int;
    f.record['marks'] = saved['marks'] as List;
    f.db['books'] = <String, dynamic>{_id: f.record};
    await f.show(t);
    final reopened = t.state(find.byType(app.Reader)) as dynamic;
    expect(verifiedAnnotationOffset(f.book.text, reopened.marks.single), at);
    expect(reopened.m['pos'], at);
    expect(t.takeException(), isNull);
  });

  testWidgets('annotation dashboard classifies and persists edits and deletes', (
    t,
  ) async {
    const plainQuote = '第一处高亮句子。';
    const noteQuote = '第二处带笔记句子。';
    final text =
        '开头段落。$plainQuote 中间内容。$noteQuote 结尾段落。${'后续正文。' * 80}';
    final plainAt = text.indexOf(plainQuote);
    final noteAt = text.indexOf(noteQuote);
    Map<String, dynamic> mark(int at, String quote, int color, String note) => {
      'a': at,
      'b': at + quote.length,
      'q': quote,
      'color': color,
      'note': note,
      'day': at == plainAt ? '2026-12-20' : '2026-12-21',
    };
    final f = _ReaderFixture()
      ..attach(
        t,
        text,
        marks: <dynamic>[
          mark(plainAt, plainQuote, 1, ''),
          mark(noteAt, noteQuote, 3, '已有笔记'),
        ],
      );
    await f.show(t);
    await t.tapAt(const Offset(195, 400));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(CupertinoIcons.bookmark));
    await t.pumpAndSettle();
    expect(find.text('高亮与批注'), findsOneWidget);
    expect(find.text(plainQuote), findsOneWidget);
    expect(find.text('已有笔记'), findsNothing);

    await t.tap(find.text('笔记'));
    await t.pumpAndSettle();
    expect(find.text('已有笔记'), findsOneWidget);
    expect(find.text(plainQuote), findsNothing);
    await t.tap(find.text('高亮'));
    await t.pumpAndSettle();

    // 给纯高亮添加笔记：从“高亮”分类移入“笔记”分类并立即持久化。
    await t.tap(find.byIcon(CupertinoIcons.ellipsis));
    await t.pumpAndSettle();
    await t.tap(find.text('编辑笔记'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(CupertinoTextField).last, '新增的阅读笔记');
    await t.tap(find.text('保存'));
    await t.pumpAndSettle();
    expect(find.text('暂无高亮'), findsOneWidget);
    expect(f.disk['books'][_id]['marks'][0]['note'], '新增的阅读笔记');
    await t.pump(const Duration(milliseconds: 100));
    expect(f.disk['books'][_id]['marks'][0]['note'], '新增的阅读笔记');

    await t.tap(find.text('笔记'));
    await t.pumpAndSettle();
    expect(find.text('新增的阅读笔记'), findsOneWidget);
    expect(find.text('已有笔记'), findsOneWidget);

    // 删除其中一条笔记：确认后只移除目标标记，另一条保留。
    await t.tap(find.byIcon(CupertinoIcons.ellipsis).last);
    await t.pumpAndSettle();
    await t.tap(find.text('删除标记'));
    await t.pumpAndSettle();
    expect(find.text('删除此标记？'), findsOneWidget);
    await t.tap(find.text('删除高亮或笔记'));
    await t.pumpAndSettle();
    final remaining = f.disk['books'][_id]['marks'] as List;
    expect(remaining, hasLength(1));
    expect(remaining.single['note'], '已有笔记');
    expect(find.text('新增的阅读笔记'), findsNothing);
    expect(find.text('已有笔记'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('background and resume stop and restart the reading session', (
    t,
  ) async {
    final f = _ReaderFixture()..attach(t, longText(), pos: 0);
    await f.show(t);
    final reader = t.state(find.byType(app.Reader)) as dynamic;
    expect(reader.session, isNotNull);
    expect(reader.foreground, isTrue);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    expect(reader.session, isNull);
    expect(reader.foreground, isFalse);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    expect(reader.session, isNull);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(reader.foreground, isTrue);
    expect(reader.session, isNotNull);
  });
}
