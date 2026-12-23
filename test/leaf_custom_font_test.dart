import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leaf/custom_font_validator.dart';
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

  final nameRecords = <({int pid, int eid, int lid, int nid, Uint8List data})>[];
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
      expect(DefaultTextStyle.of(titleContext).style.fontFamily, 'LeafNotoSansSC');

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
      expect(app.appFontFallback(app.settings), ['LeafNotoSansSC', 'sans-serif']);
      expect(app.readerFontFallback(app.settings), ['LeafNotoSansSC', 'sans-serif']);
      expect(app.local('state').existsSync(), isTrue);

      final otfSource = File('${sandbox.path}/source-serif.otf')
        ..writeAsBytesSync(
          _buildMinimalSfnt(
            openType: true,
            asciiFamilyName: 'TestOpenType',
          ),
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
        'fake-png.ttf': Uint8List.fromList(
          const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0],
        ),
        'collection.ttc': Uint8List.fromList(
          const [0x74, 0x74, 0x63, 0x66, 0, 1, 0, 0, 0, 0, 0, 1],
        ),
        'web.woff': Uint8List.fromList(
          const [0x77, 0x4F, 0x46, 0x46, 0, 1, 0, 0, 0, 0, 0, 1],
        ),
        'truncated.ttf': Uint8List.fromList(const [0, 1, 0, 0, 0, 8, 0, 0, 0, 0, 0, 0]),
        'bad-magic.ttf': _buildMinimalSfnt(openType: false, headMagic: 0x12345678),
        'zero-glyphs.ttf': _buildMinimalSfnt(openType: false, numGlyphs: 0),
        'no-cmap.ttf': _buildMinimalSfnt(openType: false, includeCmap: false),
        'no-outline.ttf': _buildMinimalSfnt(openType: false, includeOutline: false),
        'oob-table.ttf': _buildMinimalSfnt(openType: false, corruptTableOffset: true),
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
        expect(src.existsSync(), isFalse, reason: '${item.key} staged source must be deleted');
      }

      app.customFontStore.setRegisterForTesting((family, bytes) async {
        throw StateError('engine rejected font');
      });
      final validSrc = File('${sandbox.path}/engine-fail.ttf')
        ..writeAsBytesSync(_buildMinimalSfnt(openType: false, asciiFamilyName: 'BadEngine'));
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
        ..writeAsBytesSync(_buildMinimalSfnt(openType: false, chineseFullName: '字体甲'));
      final srcB = File('${sandbox.path}/b.ttf')
        ..writeAsBytesSync(_buildMinimalSfnt(openType: false, chineseFullName: '字体乙'));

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
    testWidgets('展示中文预览、导入自定义字体立即切换全局与预览、删除后回退思源黑体', (tester) async {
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

      await tester.pumpWidget(
        const CupertinoApp(
          locale: Locale('zh', 'CN'),
          home: app.FontManagementPage(),
        ),
      );
      await tester.pumpAndSettle();

      Text previewText() => tester.widget<Text>(
        find.byKey(const ValueKey('font-preview-text')),
      );
      expect(previewText().style?.fontFamily, 'LeafNotoSansSC');
      expect(find.text('思源黑体（默认）'), findsOneWidget);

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
      expect(previewText().style?.fontFamily, imported.family);
      expect(
        previewText().style?.fontFamilyFallback,
        ['LeafNotoSansSC', 'sans-serif'],
      );
      expect(find.byKey(ValueKey('custom-font-row-${imported.id}')), findsOneWidget);

      await tester.tap(find.byKey(ValueKey('custom-font-delete-${imported.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除字体'));
      await tester.pump();
      for (var i = 0; i < 40 && app.customFontEntries(app.settings).isNotEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(app.customFontEntries(app.settings), isEmpty);
      expect(app.activeFontId(app.settings), app.defaultAppFontId);
      expect(previewText().style?.fontFamily, 'LeafNotoSansSC');
    });
  });
}
