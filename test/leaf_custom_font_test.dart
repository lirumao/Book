import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leaf/custom_font_validator.dart';
import 'package:leaf/design_tokens.dart';
import 'package:leaf/engine.dart';
import 'package:leaf/main.dart' as app;

Uint8List _buildMinimalSfnt({
  required bool openType,
  String? chineseFullName,
  String? asciiFamilyName,
  int headMagic = 0x5F0F3CF5,
  int unitsPerEm = 1000,
  int numGlyphs = 4,
  bool includeCmap = true,
  bool includeOutline = true,
  bool corruptTableOffset = false,
}) {
  final tables = <String, Uint8List>{};

  final head = ByteData(54)
    ..setUint32(0, 0x00010000, Endian.big)
    ..setUint32(12, headMagic, Endian.big)
    ..setUint16(18, unitsPerEm, Endian.big);
  tables['head'] = head.buffer.asUint8List();
  tables['hhea'] = Uint8List(36);

  final maxp = ByteData(6)
    ..setUint32(0, openType ? 0x00005000 : 0x00010000, Endian.big)
    ..setUint16(4, numGlyphs, Endian.big);
  tables['maxp'] = maxp.buffer.asUint8List();
  tables['hmtx'] = Uint8List(16);

  if (includeCmap) {
    final cmap = ByteData(20)
      ..setUint16(0, 0, Endian.big)
      ..setUint16(2, 1, Endian.big)
      ..setUint16(4, 3, Endian.big)
      ..setUint16(6, 1, Endian.big)
      ..setUint32(8, 12, Endian.big)
      ..setUint16(12, 4, Endian.big)
      ..setUint16(14, 8, Endian.big);
    tables['cmap'] = cmap.buffer.asUint8List();
  }

  final nameRecords =
      <({int pid, int eid, int lid, int nid, Uint8List data})>[];
  if (asciiFamilyName != null) {
    nameRecords.add((
      pid: 1,
      eid: 0,
      lid: 0,
      nid: 1,
      data: Uint8List.fromList(latin1.encode(asciiFamilyName)),
    ));
  }
  if (chineseFullName != null) {
    final utf16 = BytesBuilder();
    for (final unit in chineseFullName.codeUnits) {
      utf16.addByte((unit >> 8) & 0xff);
      utf16.addByte(unit & 0xff);
    }
    nameRecords.add((
      pid: 3,
      eid: 1,
      lid: 0x0804,
      nid: 4,
      data: utf16.toBytes(),
    ));
  }
  final nameHeaderSize = 6 + nameRecords.length * 12;
  final nameBody = BytesBuilder();
  final nameHeader = ByteData(nameHeaderSize)
    ..setUint16(0, 0, Endian.big)
    ..setUint16(2, nameRecords.length, Endian.big)
    ..setUint16(4, nameHeaderSize, Endian.big);
  for (var i = 0; i < nameRecords.length; i++) {
    final rec = nameRecords[i];
    final strOff = nameBody.length;
    nameBody.add(rec.data);
    final base = 6 + i * 12;
    nameHeader
      ..setUint16(base, rec.pid, Endian.big)
      ..setUint16(base + 2, rec.eid, Endian.big)
      ..setUint16(base + 4, rec.lid, Endian.big)
      ..setUint16(base + 6, rec.nid, Endian.big)
      ..setUint16(base + 8, rec.data.length, Endian.big)
      ..setUint16(base + 10, strOff, Endian.big);
  }
  final nameTable = BytesBuilder()
    ..add(nameHeader.buffer.asUint8List())
    ..add(nameBody.toBytes());
  tables['name'] = nameTable.toBytes();

  if (includeOutline) {
    if (openType) {
      tables['CFF '] = Uint8List.fromList(const [1, 0, 4, 1, 0, 0, 0, 0]);
    } else {
      tables['glyf'] = Uint8List(16);
      tables['loca'] = Uint8List(16);
    }
  }

  final tags = tables.keys.toList()..sort();
  final numTables = tags.length;
  final headerLen = 12 + numTables * 16;
  var offset = headerLen;
  final out = BytesBuilder();
  final header = ByteData(headerLen)
    ..setUint32(0, openType ? 0x4F54544F : 0x00010000, Endian.big)
    ..setUint16(4, numTables, Endian.big);
  for (var i = 0; i < numTables; i++) {
    final tag = tags[i];
    final body = tables[tag]!;
    final rec = 12 + i * 16;
    for (var j = 0; j < 4; j++) {
      header.setUint8(rec + j, tag.codeUnitAt(j));
    }
    header
      ..setUint32(rec + 4, 0, Endian.big)
      ..setUint32(
        rec + 8,
        corruptTableOffset && i == numTables - 1 ? offset + 4096 : offset,
        Endian.big,
      )
      ..setUint32(rec + 12, body.length, Endian.big);
    offset += (body.length + 3) & ~3;
  }
  out.add(header.buffer.asUint8List());
  for (final tag in tags) {
    final body = tables[tag]!;
    out.add(body);
    final pad = ((body.length + 3) & ~3) - body.length;
    if (pad > 0) out.add(Uint8List(pad));
  }
  return out.toBytes();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory sandbox;
  final registeredFamilies = <String>[];

  Future<void> resetAppState(Directory dir) async {
    app.root = dir.path;
    app.db = {
      'version': 1,
      'books': <String, dynamic>{},
      'events': <dynamic>[],
      'settings': <String, dynamic>{},
    };
    app.failure.value = null;
    app.customFontStore.resetForTesting();
    registeredFamilies.clear();
  }

  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('leaf-custom-font-test-');
    await resetAppState(sandbox);
    app.customFontStore.setRegisterForTesting((family, bytes) async {
      registeredFamilies.add(family);
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(app.bridge, null);
    app.customFontStore.setRegisterForTesting(null);
    app.customFontStore.resetForTesting();
    if (await sandbox.exists()) {
      await sandbox.delete(recursive: true);
    }
  });

  group('默认字体（思源黑体 / Noto Sans SC）与渲染', () {
    test('默认解析为 LeafNotoSansSC，旧 pingfang-sc 键平滑迁移', () {
      expect(app.activeFontId({}), app.defaultAppFontId);
      expect(app.readerFamily({}), 'LeafNotoSansSC');
      expect(app.appFontFamily({}), 'LeafNotoSansSC');
      expect(app.readerFontLabel({}), '思源黑体');
      expect(app.readerFontFallback({}), ['sans-serif']);

      expect(app.activeFontId({'font': 'pingfang-sc'}), app.defaultAppFontId);
      expect(app.readerFamily({'font': 'pingfang-sc'}), 'LeafNotoSansSC');
      expect(app.readerFontLabel({'font': 'pingfang-sc'}), '思源黑体');
    });

    test('随包 NotoSansSC-Regular.otf 合法并可通过 FontLoader 加载渲染默认界面与阅读页', () async {
      final bundled = File('typefaces/NotoSansSC-Regular.otf');
      expect(bundled.existsSync(), isTrue);
      final bytes = await bundled.readAsBytes();
      final info = validateFontBytes(bytes);
      expect(info.extension, 'otf');
      expect(info.numGlyphs, greaterThan(10000));

      final loader = FontLoader('LeafNotoSansSC')
        ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
      await loader.load();
    });

    testWidgets('默认字体同时应用于全局 UI 与阅读器正文布局', (tester) async {
      await tester.pumpWidget(const app.Leaf());
      await tester.pumpAndSettle();

      final shelfTitle = tester.widget<Text>(
        find.byKey(const ValueKey('shelf-title')),
      );
      final titleContext = tester.element(
        find.byKey(const ValueKey('shelf-title')),
      );
      expect(shelfTitle.data, '书库');
      expect(
        DefaultTextStyle.of(titleContext).style.fontFamily,
        'LeafNotoSansSC',
      );

      final book = Book('默认字体测试书')
        ..addBlock('第一章 思源黑体', level: 1)
        ..addBlock('岁月如流，书页常新。山川异域，风月同天。')
        ..finish();
      final layout = app.Layout(book, const Size(360, 640), app.settings);
      final painter = layout.painter(book.blocks[1]);
      expect(painter.text!.style!.fontFamily, 'LeafNotoSansSC');
      expect(painter.text!.style!.fontFamilyFallback, ['sans-serif']);
      painter.dispose();
    });
  });

  group('自定义字体校验与导入', () {
    test('成功导入合法 .ttf 与 .otf，复制到应用私有目录并动态注册与切换', () async {
      final ttfSource = File('${sandbox.path}/source-sample.ttf')
        ..writeAsBytesSync(
          _buildMinimalSfnt(
            openType: false,
            chineseFullName: '测试楷体',
            asciiFamilyName: 'TestKai',
          ),
        );

      final entry = await app.customFontStore.importFromFile(
        sourcePath: ttfSource.path,
        originalDisplayName: 'source-sample.ttf',
        deleteSourceAfterImport: true,
        selectAfterImport: true,
      );

      expect(entry.name, '测试楷体');
      expect(entry.extension, 'ttf');
      expect(ttfSource.existsSync(), isFalse);
      final storedFile = app.customFontStore.fileFor(entry);
      expect(storedFile.existsSync(), isTrue);
      expect(storedFile.parent.path, app.customFontStore.fontsDirectory.path);
      expect(registeredFamilies, [entry.family]);
      expect(app.activeFontId(app.settings), entry.fontId);
      expect(app.appFontFamily(app.settings), entry.family);
      expect(app.readerFamily(app.settings), entry.family);
      expect(app.appFontFallback(app.settings), [
        'LeafNotoSansSC',
        'sans-serif',
      ]);
      expect(app.readerFontFallback(app.settings), [
        'LeafNotoSansSC',
        'sans-serif',
      ]);
      expect(app.local('state').existsSync(), isTrue);

      final otfSource = File('${sandbox.path}/source-serif.otf')
        ..writeAsBytesSync(
          _buildMinimalSfnt(openType: true, asciiFamilyName: 'TestOpenType'),
        );
      final otfEntry = await app.customFontStore.importFromFile(
        sourcePath: otfSource.path,
        originalDisplayName: 'source-serif.otf',
        selectAfterImport: false,
      );
      expect(otfEntry.extension, 'otf');
      expect(otfEntry.name, 'TestOpenType');
      expect(app.customFontEntries(app.settings).length, 2);
      expect(app.activeFontId(app.settings), entry.fontId);
    });

    test('拒绝各类非法或损坏文件，明确报错且私有目录不留任何残留', () async {
      final invalidCases = <String, Uint8List>{
        'empty.ttf': Uint8List(0),
        'plain.ttf': Uint8List.fromList(utf8.encode('not a font file at all')),
        'fake-png.ttf': Uint8List.fromList(const [
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
          0,
          0,
          0,
          0,
        ]),
        'collection.ttc': Uint8List.fromList(const [
          0x74,
          0x74,
          0x63,
          0x66,
          0,
          1,
          0,
          0,
          0,
          0,
          0,
          1,
        ]),
        'web.woff': Uint8List.fromList(const [
          0x77,
          0x4F,
          0x46,
          0x46,
          0,
          1,
          0,
          0,
          0,
          0,
          0,
          1,
        ]),
        'truncated.ttf': Uint8List.fromList(const [
          0,
          1,
          0,
          0,
          0,
          8,
          0,
          0,
          0,
          0,
          0,
          0,
        ]),
        'bad-magic.ttf': _buildMinimalSfnt(
          openType: false,
          headMagic: 0x12345678,
        ),
        'zero-glyphs.ttf': _buildMinimalSfnt(openType: false, numGlyphs: 0),
        'no-cmap.ttf': _buildMinimalSfnt(openType: false, includeCmap: false),
        'no-outline.ttf': _buildMinimalSfnt(
          openType: false,
          includeOutline: false,
        ),
        'oob-table.ttf': _buildMinimalSfnt(
          openType: false,
          corruptTableOffset: true,
        ),
      };

      for (final item in invalidCases.entries) {
        final src = File('${sandbox.path}/${item.key}')
          ..writeAsBytesSync(item.value);
        await expectLater(
          app.customFontStore.importFromFile(
            sourcePath: src.path,
            originalDisplayName: item.key,
            deleteSourceAfterImport: true,
          ),
          throwsA(isA<FontValidationException>()),
          reason: 'Expected ${item.key} to be rejected',
        );
        expect(
          src.existsSync(),
          isFalse,
          reason: '${item.key} staged source must be deleted',
        );
      }

      app.customFontStore.setRegisterForTesting((family, bytes) async {
        throw StateError('engine rejected font');
      });
      final validSrc = File('${sandbox.path}/engine-fail.ttf')
        ..writeAsBytesSync(
          _buildMinimalSfnt(openType: false, asciiFamilyName: 'BadEngine'),
        );
      await expectLater(
        app.customFontStore.importFromFile(
          sourcePath: validSrc.path,
          originalDisplayName: 'engine-fail.ttf',
          deleteSourceAfterImport: true,
        ),
        throwsA(isA<FontValidationException>()),
      );

      final fontsDir = app.customFontStore.fontsDirectory;
      final leftovers = fontsDir.existsSync() ? fontsDir.listSync() : const [];
      expect(leftovers, isEmpty);
      expect(app.customFontEntries(app.settings), isEmpty);
      expect(app.activeFontId(app.settings), app.defaultAppFontId);
    });
  });

  group('删除回退与重启持久化恢复', () {
    test('删除正在使用的自定义字体后自动回退思源黑体并删除私有文件', () async {
      final srcA = File('${sandbox.path}/a.ttf')
        ..writeAsBytesSync(
          _buildMinimalSfnt(openType: false, chineseFullName: '字体甲'),
        );
      final srcB = File('${sandbox.path}/b.ttf')
        ..writeAsBytesSync(
          _buildMinimalSfnt(openType: false, chineseFullName: '字体乙'),
        );

      final fontA = await app.customFontStore.importFromFile(
        sourcePath: srcA.path,
        selectAfterImport: true,
      );
      final fontB = await app.customFontStore.importFromFile(
        sourcePath: srcB.path,
        selectAfterImport: false,
      );

      expect(await app.customFontStore.deleteCustomFont(fontB.id), isTrue);
      expect(app.customFontStore.fileFor(fontB).existsSync(), isFalse);
      expect(app.activeFontId(app.settings), fontA.fontId);

      expect(await app.customFontStore.deleteCustomFont(fontA.id), isTrue);
      expect(app.customFontStore.fileFor(fontA).existsSync(), isFalse);
      expect(app.customFontEntries(app.settings), isEmpty);
      expect(app.activeFontId(app.settings), app.defaultAppFontId);
      expect(app.appFontFamily(app.settings), 'LeafNotoSansSC');
      expect(app.readerFamily(app.settings), 'LeafNotoSansSC');
      expect(app.readerFontLabel(app.settings), '思源黑体');
    });

    test('杀掉进程重启后持久化恢复所选自定义字体与 FontLoader 注册；文件缺失时安全兜底', () async {
      final src = File('${sandbox.path}/persist.ttf')
        ..writeAsBytesSync(
          _buildMinimalSfnt(openType: false, chineseFullName: '持久字体'),
        );
      final imported = await app.customFontStore.importFromFile(
        sourcePath: src.path,
        selectAfterImport: true,
      );
      expect(app.activeFontId(app.settings), imported.fontId);
      expect(app.local('state').existsSync(), isTrue);

      final savedBytes = app.local('state').readAsStringSync();
      app.db = jsonDecode(savedBytes) as RowData;
      app.customFontStore.resetForTesting();
      registeredFamilies.clear();

      await app.customFontStore.restoreOnStartup();

      expect(app.activeFontId(app.settings), imported.fontId);
      expect(app.appFontFamily(app.settings), imported.family);
      expect(app.readerFamily(app.settings), imported.family);
      expect(app.readerFontLabel(app.settings), '持久字体');
      expect(registeredFamilies, [imported.family]);
      expect(app.customFontStore.isRegistered(imported.id), isTrue);

      await app.customFontStore.fileFor(imported).delete();
      app.customFontStore.resetForTesting();
      registeredFamilies.clear();
      await app.customFontStore.restoreOnStartup();

      expect(app.activeFontId(app.settings), app.defaultAppFontId);
      expect(app.appFontFamily(app.settings), 'LeafNotoSansSC');
      expect(app.customFontEntries(app.settings), isEmpty);
    });
  });

  group('字体管理页 UI 流程', () {
    Future<void> pumpFontPage(
      WidgetTester tester, {
      Brightness brightness = Brightness.light,
      Size size = const Size(393, 852),
      double textScale = 1,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        CupertinoApp(
          theme: CupertinoThemeData(brightness: brightness),
          locale: const Locale('zh', 'CN'),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const app.FontManagementPage(),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<app.CustomFontEntry> addCustomFont(
      WidgetTester tester,
      String name, {
      bool select = false,
    }) async {
      final source = File('${sandbox.path}/$name.ttf')
        ..writeAsBytesSync(
          _buildMinimalSfnt(openType: false, chineseFullName: name),
        );
      final entry = await tester.runAsync(
        () => app.customFontStore.importFromFile(
          sourcePath: source.path,
          originalDisplayName: '$name.ttf',
          deleteSourceAfterImport: true,
          selectAfterImport: select,
        ),
      );
      return entry!;
    }

    Text textByKey(WidgetTester tester, String key) =>
        tester.widget<Text>(find.byKey(ValueKey(key)));

    testWidgets('编辑式极简布局、字号、间距与颜色符合视觉规范', (tester) async {
      await pumpFontPage(tester);
      final titleContext = tester.element(
        find.byKey(const ValueKey('font-page-title')),
      );
      Color resolved(Color color) {
        final value = CupertinoDynamicColor.resolve(color, titleContext);
        return value is CupertinoDynamicColor ? Color(value.toARGB32()) : value;
      }

      final scaffold = tester.widget<CupertinoPageScaffold>(
        find.byType(CupertinoPageScaffold),
      );
      expect(resolved(scaffold.backgroundColor!), const Color(0xFFFFFFFF));

      final title = textByKey(tester, 'font-page-title');
      expect(title.data, '字体管理');
      expect(title.style?.fontSize, 16);
      expect(title.style?.fontFamily, app.defaultAppFontFamily);
      expect(
        tester.getRect(find.byKey(const ValueKey('font-page-title'))).center.dx,
        closeTo(393 / 2, 0.5),
      );

      final backIconFinder = find.descendant(
        of: find.byKey(const ValueKey('font-back-action')),
        matching: find.byType(Icon),
      );
      final backIcon = tester.widget<Icon>(backIconFinder);
      expect(backIcon.icon, CupertinoIcons.back);
      expect(backIcon.size, 22);
      expect(tester.getRect(backIconFinder).left, closeTo(24, 0.01));

      final importText = textByKey(tester, 'font-import-label');
      expect(importText.data, '导入');
      expect(importText.style?.fontSize, 13);
      expect(importText.style?.fontFamily, app.defaultAppFontFamily);
      expect(resolved(importText.style!.color!), const Color(0xFF3267AD));
      expect(
        tester.getRect(find.byKey(const ValueKey('font-import-label'))).right,
        closeTo(393 - 24, 0.01),
      );

      expect(find.text('阅读预览'), findsOneWidget);
      final currentLabel = textByKey(tester, 'font-current-label');
      expect(currentLabel.data, '思源黑体');
      expect(currentLabel.style?.fontFamily, app.defaultAppFontFamily);
      expect(resolved(currentLabel.style!.color!), const Color(0xFF3267AD));

      final previewFinder = find.byKey(const ValueKey('font-preview-text'));
      final preview = tester.widget<Text>(previewFinder);
      expect(preview.data, '山川异域，风月同天。\n一字一句，皆见心境。');
      expect(preview.style?.fontFamily, app.defaultAppFontFamily);
      expect(preview.style?.fontSize, 22);
      expect(preview.style?.fontWeight, FontWeight.w400);
      expect(preview.style?.height, 1.85);
      expect(preview.style?.letterSpacing, 1.4);
      final previewRect = tester.getRect(previewFinder);
      expect(previewRect.left, closeTo(24, 0.01));
      expect(previewRect.height, closeTo(22 * 1.85 * 2, 1));
      expect(preview.maxLines, 2);

      final latinPreview = textByKey(tester, 'font-latin-preview');
      expect(latinPreview.data, contains('0123456789'));
      expect(latinPreview.style?.fontFamily, app.defaultAppFontFamily);
      expect(latinPreview.style?.fontSize, 13);
      final usage = textByKey(tester, 'font-usage-status');
      expect(usage.data, '使用中');
      expect(usage.style?.fontFamily, app.defaultAppFontFamily);
      expect(resolved(usage.style!.color!), const Color(0xFF3267AD));

      final dividerFinder = find.byKey(const ValueKey('font-section-divider'));
      final divider = tester.widget<Container>(dividerFinder);
      expect(divider.constraints?.maxHeight, 0.5);
      expect(resolved(divider.color!), const Color(0xFFEFF0F2));
      expect(tester.getSize(dividerFinder).height, 0.5);
      expect(tester.getRect(dividerFinder).left, 24);
      expect(tester.getRect(dividerFinder).width, 393 - 48);

      const categoryKeys = [
        ('all', '全部字体'),
        ('builtin', '内置'),
        ('imported', '已导入'),
        ('manage', '管理'),
      ];
      Rect? previousCategoryRect;
      for (var i = 0; i < categoryKeys.length; i++) {
        final (keyName, label) = categoryKeys[i];
        final category = textByKey(tester, 'font-category-label-$keyName');
        expect(category.data, label);
        expect(category.style?.fontSize, 13);
        expect(category.style?.fontFamily, app.defaultAppFontFamily);
        final selected = i == 0;
        expect(
          category.style?.fontWeight,
          selected ? FontWeight.w600 : FontWeight.w400,
        );
        expect(
          resolved(category.style!.color!),
          selected ? const Color(0xFF3267AD) : _fontSecondary,
        );
        final rect = tester.getRect(
          find.byKey(ValueKey('font-category-label-$keyName')),
        );
        if (previousCategoryRect != null) {
          expect(rect.left - previousCategoryRect.right, closeTo(23, 0.01));
        }
        previousCategoryRect = rect;
      }

      for (final keyId in ['noto-sans-sc', 'sans', 'serif']) {
        expect(
          tester.getSize(find.byKey(ValueKey('builtin-font-$keyId'))).height,
          66,
        );
        final glyph = textByKey(tester, 'font-glyph-$keyId');
        expect(glyph.data, '永和');
        expect(glyph.style?.fontSize, 23);
        final glyphRect = tester.getRect(
          find.byKey(ValueKey('font-glyph-$keyId')),
        );
        expect(glyphRect.width, 51);
        expect(glyphRect.left, closeTo(24, 0.01));
        final nameFinder = find.byKey(ValueKey('font-name-$keyId'));
        final name = tester.widget<Text>(nameFinder);
        expect(name.style?.fontSize, 14);
        expect(name.style?.fontWeight, FontWeight.w500);
        expect(name.style?.fontFamily, app.defaultAppFontFamily);
        expect(tester.getRect(nameFinder).left, closeTo(24 + 51 + 16, 0.01));
        final subtitleFinder = find.byKey(ValueKey('font-subtitle-$keyId'));
        final subtitle = tester.widget<Text>(subtitleFinder);
        expect(subtitle.style?.fontSize, 11);
        expect(subtitle.style?.fontFamily, app.defaultAppFontFamily);
        expect(resolved(subtitle.style!.color!), const Color(0xFF999DA5));
        expect(
          tester.getRect(subtitleFinder).top -
              tester.getRect(nameFinder).bottom,
          closeTo(5, 0.01),
        );
      }

      final defaultGlyph = textByKey(tester, 'font-glyph-noto-sans-sc');
      expect(defaultGlyph.style?.fontFamily, 'LeafNotoSansSC');
      final selectedFinder = find.byKey(
        const ValueKey('font-selected-noto-sans-sc'),
      );
      final selectedIcon = tester.widget<Icon>(selectedFinder);
      expect(selectedIcon.size, 19);
      expect(resolved(selectedIcon.color!), const Color(0xFF3267AD));
      expect(selectedFinder, findsOneWidget);

      expect(find.byType(CupertinoListSection), findsNothing);
      expect(find.byKey(const ValueKey('font-preview-card')), findsNothing);
      expect(find.byIcon(CupertinoIcons.trash), findsNothing);
    });

    testWidgets('默认展示全部字体，分类筛选仅改变文字选中态，管理仅对已导入字体显示移除入口', (tester) async {
      final older = await addCustomFont(tester, '测试楷体');
      final current = await addCustomFont(tester, '测试宋体', select: true);
      await pumpFontPage(tester);

      final context = tester.element(
        find.byKey(const ValueKey('font-page-title')),
      );
      Color resolved(Color color) {
        final value = CupertinoDynamicColor.resolve(color, context);
        return value is CupertinoDynamicColor ? Color(value.toARGB32()) : value;
      }

      Text textByKey(String key) =>
          tester.widget<Text>(find.byKey(ValueKey(key)));

      void expectNoDeleteEntries() {
        expect(find.byIcon(CupertinoIcons.trash), findsNothing);
        expect(
          find.byKey(ValueKey('custom-font-delete-${older.id}')),
          findsNothing,
        );
        expect(
          find.byKey(ValueKey('custom-font-delete-${current.id}')),
          findsNothing,
        );
      }

      // 默认：全部字体，仅当前字体带蓝色选中标记。
      for (final keyId in ['noto-sans-sc', 'sans', 'serif']) {
        expect(find.byKey(ValueKey('builtin-font-$keyId')), findsOneWidget);
      }
      expect(
        find.byKey(ValueKey('custom-font-row-${older.id}')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('custom-font-row-${current.id}')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('font-selected-noto-sans-sc')),
        findsNothing,
      );
      expect(
        find.byKey(ValueKey('font-selected-${current.id}')),
        findsOneWidget,
      );
      expect(textByKey('font-current-label').data, '测试宋体');
      expectNoDeleteEntries();

      // 字体隔离：界面文字统一使用 UI 字体，只有预览和对应字形使用阅读字体。
      for (final key in [
        'font-page-title',
        'font-import-label',
        'font-current-label',
        'font-category-label-all',
        'font-category-label-builtin',
        'font-category-label-imported',
        'font-category-label-manage',
        'font-name-noto-sans-sc',
        'font-name-sans',
        'font-name-serif',
        'font-name-${older.id}',
        'font-name-${current.id}',
        'font-subtitle-${older.id}',
        'font-subtitle-${current.id}',
      ]) {
        expect(
          textByKey(key).style?.fontFamily,
          app.defaultAppFontFamily,
          reason: '$key 必须使用统一 UI 字体',
        );
      }
      final preview = textByKey('font-preview-text');
      expect(preview.style?.fontFamily, current.family);
      expect(preview.style?.fontFamilyFallback, [
        app.defaultAppFontFamily,
        'sans-serif',
      ]);
      expect(textByKey('font-latin-preview').style?.fontFamily, current.family);
      expect(
        textByKey('font-glyph-${current.id}').style?.fontFamily,
        current.family,
      );
      expect(
        textByKey('font-glyph-${older.id}').style?.fontFamily,
        older.family,
      );
      expect(
        textByKey('font-glyph-noto-sans-sc').style?.fontFamily,
        'LeafNotoSansSC',
      );
      expect(textByKey('font-glyph-sans').style?.fontFamily, 'sans-serif');
      expect(textByKey('font-glyph-serif').style?.fontFamily, 'serif');

      Future<void> tapCategory(String keyName) async {
        await tester.tap(find.byKey(ValueKey('font-category-$keyName')));
        await tester.pumpAndSettle();
      }

      // 内置：只保留内置字体，分类本身只改变颜色与字重。
      await tapCategory('builtin');
      expect(
        find.byKey(const ValueKey('builtin-font-noto-sans-sc')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('builtin-font-sans')), findsOneWidget);
      expect(find.byKey(const ValueKey('builtin-font-serif')), findsOneWidget);
      expect(find.byKey(ValueKey('custom-font-row-${older.id}')), findsNothing);
      expect(
        find.byKey(ValueKey('custom-font-row-${current.id}')),
        findsNothing,
      );
      final builtinTab = textByKey('font-category-label-builtin');
      final allTab = textByKey('font-category-label-all');
      expect(builtinTab.style?.fontWeight, FontWeight.w600);
      expect(resolved(builtinTab.style!.color!), const Color(0xFF3267AD));
      expect(allTab.style?.fontWeight, FontWeight.w400);
      expect(resolved(allTab.style!.color!), _fontSecondary);
      expectNoDeleteEntries();

      // 已导入：只保留已导入字体。
      await tapCategory('imported');
      expect(
        find.byKey(const ValueKey('builtin-font-noto-sans-sc')),
        findsNothing,
      );
      expect(
        find.byKey(ValueKey('custom-font-row-${older.id}')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('custom-font-row-${current.id}')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('font-selected-${current.id}')),
        findsOneWidget,
      );
      expectNoDeleteEntries();

      // 管理：展示全部字体，只有已导入字体出现移除入口，当前选中标记保留。
      await tapCategory('manage');
      expect(
        find.byKey(const ValueKey('builtin-font-noto-sans-sc')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('builtin-font-sans')), findsOneWidget);
      expect(find.byKey(const ValueKey('builtin-font-serif')), findsOneWidget);
      expect(
        find.byKey(ValueKey('custom-font-row-${older.id}')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('custom-font-row-${current.id}')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('custom-font-delete-${older.id}')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('custom-font-delete-${current.id}')),
        findsOneWidget,
      );
      for (final keyId in ['noto-sans-sc', 'sans', 'serif']) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey('builtin-font-$keyId')),
            matching: find.byIcon(CupertinoIcons.trash),
          ),
          findsNothing,
        );
      }
      expect(
        find.byKey(const ValueKey('font-selected-noto-sans-sc')),
        findsNothing,
      );
      expect(
        find.byKey(ValueKey('font-selected-${current.id}')),
        findsOneWidget,
      );
      final manageTab = textByKey('font-category-label-manage');
      expect(manageTab.style?.fontWeight, FontWeight.w600);
      expect(resolved(manageTab.style!.color!), const Color(0xFF3267AD));

      // 返回全部字体后恢复普通模式。
      await tapCategory('all');
      expect(
        find.byKey(ValueKey('custom-font-row-${older.id}')),
        findsOneWidget,
      );
      expectNoDeleteEntries();
    });

    testWidgets('点击字体立即更新预览、选中标记并持久化选择', (tester) async {
      await pumpFontPage(tester);
      Text previewText() => textByKey(tester, 'font-preview-text');

      await tester.tap(find.byKey(const ValueKey('builtin-font-serif')));
      await tester.pumpAndSettle();
      expect(app.settings['font'], 'serif');
      expect(previewText().style?.fontFamily, 'serif');
      expect(previewText().style?.fontFamilyFallback, [
        app.defaultAppFontFamily,
        'sans-serif',
      ]);
      expect(find.byKey(const ValueKey('font-selected-serif')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('font-selected-noto-sans-sc')),
        findsNothing,
      );
      expect(textByKey(tester, 'font-current-label').data, '系统宋体');
      expect(
        textByKey(tester, 'font-name-serif').style?.fontFamily,
        app.defaultAppFontFamily,
      );
      expect(
        textByKey(tester, 'font-page-title').style?.fontFamily,
        app.defaultAppFontFamily,
      );
      expect(app.local('state').readAsStringSync(), contains('"font":"serif"'));

      await tester.tap(find.byKey(const ValueKey('builtin-font-noto-sans-sc')));
      await tester.pumpAndSettle();
      expect(app.activeFontId(app.settings), app.defaultAppFontId);
      expect(previewText().style?.fontFamily, 'LeafNotoSansSC');
      expect(
        find.byKey(const ValueKey('font-selected-noto-sans-sc')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('font-selected-serif')), findsNothing);
    });

    testWidgets('真实导入后立即切换预览与字形，管理模式下删除当前字体回退思源黑体', (tester) async {
      final stagedPath = '${sandbox.path}/staged-ui-font.ttf';
      File(stagedPath).writeAsBytesSync(
        _buildMinimalSfnt(openType: false, chineseFullName: '界面测试字体'),
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(app.bridge, (call) async {
            if (call.method == 'pickFont') {
              return <dynamic>['界面测试字体.ttf', stagedPath];
            }
            if (call.method == 'systemAppearance') return 'light';
            if (call.method == 'takeExternalBooks') return <dynamic>[];
            return null;
          });

      await pumpFontPage(tester);
      Text previewText() => textByKey(tester, 'font-preview-text');
      expect(previewText().style?.fontFamily, 'LeafNotoSansSC');
      expect(textByKey(tester, 'font-name-noto-sans-sc').data, '思源黑体');
      expect(find.byIcon(CupertinoIcons.trash), findsNothing);

      await tester.tap(find.byKey(const ValueKey('font-import-action')));
      await tester.pump();
      for (var i = 0; i < 80; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
        if (find.byType(CupertinoActivityIndicator).evaluate().isEmpty &&
            app.customFontEntries(app.settings).isNotEmpty) {
          break;
        }
      }
      expect(find.byType(CupertinoActivityIndicator), findsNothing);
      await tester.pumpAndSettle();

      final entries = app.customFontEntries(app.settings);
      expect(entries.length, 1);
      final imported = entries.single;
      expect(imported.name, '界面测试字体');
      expect(app.customFontStore.isRegistered(imported.id), isTrue);
      expect(app.activeFontId(app.settings), imported.fontId);
      expect(previewText().style?.fontFamily, imported.family);
      expect(previewText().style?.fontFamilyFallback, [
        'LeafNotoSansSC',
        'sans-serif',
      ]);
      expect(
        textByKey(tester, 'font-latin-preview').style?.fontFamily,
        imported.family,
      );
      expect(
        textByKey(tester, 'font-glyph-${imported.id}').style?.fontFamily,
        imported.family,
      );
      expect(textByKey(tester, 'font-name-${imported.id}').data, '界面测试字体');
      expect(
        textByKey(tester, 'font-name-${imported.id}').style?.fontFamily,
        app.defaultAppFontFamily,
      );
      expect(textByKey(tester, 'font-current-label').data, '界面测试字体');
      expect(
        find.byKey(ValueKey('font-selected-${imported.id}')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('custom-font-row-${imported.id}')),
        findsOneWidget,
      );
      // 普通模式不显示移除入口，即使已导入字体正在使用。
      expect(find.byIcon(CupertinoIcons.trash), findsNothing);

      await tester.tap(find.byKey(const ValueKey('font-category-manage')));
      await tester.pumpAndSettle();
      final deleteFinder = find.byKey(
        ValueKey('custom-font-delete-${imported.id}'),
      );
      expect(deleteFinder, findsOneWidget);
      expect(find.byIcon(CupertinoIcons.trash), findsOneWidget);
      await tester.tap(deleteFinder);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除字体'));
      await tester.pump();
      for (
        var i = 0;
        i < 40 && app.customFontEntries(app.settings).isNotEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(app.customFontEntries(app.settings), isEmpty);
      expect(app.activeFontId(app.settings), app.defaultAppFontId);
      expect(previewText().style?.fontFamily, 'LeafNotoSansSC');
      expect(textByKey(tester, 'font-current-label').data, '思源黑体');
      expect(
        find.byKey(ValueKey('custom-font-row-${imported.id}')),
        findsNothing,
      );
      expect(find.byIcon(CupertinoIcons.trash), findsNothing);
      expect(
        find.byKey(const ValueKey('font-selected-noto-sans-sc')),
        findsOneWidget,
      );
    });

    testWidgets('长字体名称、320/360/412dp 宽度与 2 倍字号下不溢出且保持行高', (tester) async {
      const longName = '这是一个非常非常长的自定义字体名称用于验证窄屏和大字号下的布局稳定性与省略行为';
      final longFont = await addCustomFont(tester, longName, select: true);

      for (final width in [320.0, 360.0, 412.0]) {
        await pumpFontPage(tester, size: Size(width, 720), textScale: 2);
        expect(tester.takeException(), isNull, reason: '$width dp 首屏溢出');

        final title = textByKey(tester, 'font-page-title');
        expect(title.style?.fontSize, 16);
        final previewRect = tester.getRect(
          find.byKey(const ValueKey('font-preview-text')),
        );
        expect(previewRect.width, lessThanOrEqualTo(width - 48 + 0.01));
        expect(previewRect.left, greaterThanOrEqualTo(24 - 0.01));
        expect(previewRect.right, lessThanOrEqualTo(width - 24 + 0.01));

        await tester.tap(find.byKey(const ValueKey('font-category-manage')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$width dp 管理模式溢出');

        await tester.drag(
          find.byKey(const ValueKey('font-scroll-view')),
          const Offset(0, -360),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$width dp 滚动后溢出');

        final rowKey = ValueKey('custom-font-row-${longFont.id}');
        expect(find.byKey(rowKey), findsOneWidget);
        expect(tester.getSize(find.byKey(rowKey)).height, 66);
        final glyphFinder = find.byKey(ValueKey('font-glyph-${longFont.id}'));
        expect(tester.getSize(glyphFinder).width, 51);
        final glyph = tester.widget<Text>(glyphFinder);
        expect(glyph.style?.fontSize, 23);
        expect(glyph.textScaler, TextScaler.noScaling);
        expect(glyph.style?.fontFamily, longFont.family);
        final name = tester.widget<Text>(
          find.byKey(ValueKey('font-name-${longFont.id}')),
        );
        expect(name.maxLines, 1);
        expect(name.overflow, TextOverflow.ellipsis);
        final nameRect = tester.getRect(
          find.byKey(ValueKey('font-name-${longFont.id}')),
        );
        expect(nameRect.right, lessThanOrEqualTo(width - 24 + 0.01));
      }
    });

    testWidgets('深色主题沿用现有语义色，不改变纯白浅色基准与字体隔离', (tester) async {
      await pumpFontPage(tester, brightness: Brightness.dark);
      final context = tester.element(
        find.byKey(const ValueKey('font-page-title')),
      );
      Color resolved(Color color) {
        final value = CupertinoDynamicColor.resolve(color, context);
        return value is CupertinoDynamicColor ? Color(value.toARGB32()) : value;
      }

      final scaffold = tester.widget<CupertinoPageScaffold>(
        find.byType(CupertinoPageScaffold),
      );
      expect(
        resolved(scaffold.backgroundColor!),
        LeafPrimitiveColors.darkSurface,
      );
      final title = textByKey(tester, 'font-page-title');
      expect(title.style?.fontFamily, app.defaultAppFontFamily);
      expect(resolved(title.style!.color!), LeafPrimitiveColors.darkText);
      final preview = textByKey(tester, 'font-preview-text');
      expect(preview.style?.fontFamily, app.defaultAppFontFamily);
      expect(resolved(preview.style!.color!), LeafPrimitiveColors.darkText);
      expect(
        resolved(textByKey(tester, 'font-current-label').style!.color!),
        LeafPrimitiveColors.darkAccent,
      );
      expect(
        resolved(textByKey(tester, 'font-category-label-all').style!.color!),
        LeafPrimitiveColors.darkAccent,
      );
      expect(
        resolved(textByKey(tester, 'font-subtitle-noto-sans-sc').style!.color!),
        const Color(0xFF8B8E94),
      );
      final divider = tester.widget<Container>(
        find.byKey(const ValueKey('font-section-divider')),
      );
      expect(resolved(divider.color!), LeafPrimitiveColors.dividerDark);
      final selected = tester.widget<Icon>(
        find.byKey(const ValueKey('font-selected-noto-sans-sc')),
      );
      expect(resolved(selected.color!), LeafPrimitiveColors.darkAccent);
    });
  });
}

const _fontSecondary = Color(0xFF6F747C);
