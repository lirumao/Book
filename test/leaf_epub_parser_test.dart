import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:leaf/engine.dart';

import 'support/epub_fixture.dart';

Map<String, Object> _opfWithExtra(String extraManifest, {String spineExtra = ''}) {
  final base = utf8.decode(epub3Fixture()['OEBPS/content.opf']!);
  return {
    'OEBPS/content.opf': base
        .replaceFirst('</manifest>', '$extraManifest</manifest>')
        .replaceFirst('</spine>', '$spineExtra</spine>'),
  };
}

Book _diskEpub3() {
  final files = epub3Fixture();
  final temp = Directory.systemTemp.createTempSync('leaf-epub-snapshot-');
  addTearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });
  final entries = <String, int>{};
  var index = 0;
  for (final entry in files.entries) {
    entries[entry.key] = index;
    File('${temp.path}/${index++}').writeAsBytesSync(entry.value);
  }
  return epubFromFiles('山雨.epub', temp.path, entries);
}

void main() {
  group('EPUB 3 解析', () {
    test('解析元数据、导航、中文正文、插图、样式与封面', () {
      final files = epub3Fixture();
      final book = epub('山雨.epub', files);
      expect(book.title, '山雨与灯火');
      expect(book.author, '测试作者');
      expect(book.coverPath, 'OEBPS/images/cover.png');
      expect(book.cover, files['OEBPS/images/cover.png']);
      expect(book.toc.map((row) => row.$2), ['第一章 山雨', '第二章 灯火']);
      expect(book.toc.first.$1, 0);
      expect(book.toc.last.$1, greaterThan(0));
      expect(book.toc.last.$1, lessThan(book.length));
      expect(
        book.authoredNavigation.map((row) => (row.label, row.depth)),
        [
          ('第一章 山雨', 0),
          ('章节起点', 1),
          ('第二章 灯火', 0),
        ],
      );
      expect(book.authoredNavigation.last.offset, book.toc.last.$1);
      expect(book.chapterStarts, containsAll(book.toc.map((row) => row.$1)));
      expect(book.blocks.first.level, 1);
      expect(book.blocks.first.text, '第一章 山雨');
      expect(book.text, contains('山雨欲来，风满楼。“引号”、破折号——以及省略号……都在这里。'));
      expect(book.text, contains('<tag> & 100%'));
      expect(book.text, contains('𠀀'));
      expect(
        book.blocks.any((block) => block.imagePath == 'OEBPS/images/pic.png'),
        isTrue,
      );
      expect(book.text, contains('插图说明'));
      expect(book.text, contains('粗体与斜体及代码、汉。'));
      expect(
        book.blocks.any(
          (block) =>
              block.text.contains('粗体') &&
              block.runs.any((run) => run.bold),
        ),
        isTrue,
      );
      expect(
        book.blocks.any(
          (block) => block.runs.any((run) => run.italic || run.code),
        ),
        isTrue,
      );
      expect(
        book.blocks.any(
          (block) =>
              block.links.any((link) => link.target?.fragment == 'start') &&
              block.text.contains('第一章起点'),
        ),
        isTrue,
      );
      expect(book.length, book.text.length);
      expect(book.pageAt([0, book.toc.last.$1], 0), 0);
      expect(book.pageAt([0, book.toc.last.$1], book.toc.last.$1), 1);
    });

    test('firstLinearOnly 只返回首章，sectionPath 只返回目标章节', () {
      final files = epub3Fixture();
      final first = epub('山雨.epub', files, firstLinearOnly: true);
      expect(first.text, contains('山雨欲来'));
      expect(first.text, isNot(contains('灯火在雨里亮起')));
      expect(first.blocks.any((block) => block.imagePath != null), isFalse);

      final second = epub(
        '山雨.epub',
        files,
        sectionPath: 'OEBPS/text/ch2.xhtml',
      );
      expect(second.text, contains('灯火在雨里亮起'));
      expect(second.text, isNot(contains('山雨欲来')));
      expect(second.blocks.any((block) => block.imagePath != null), isTrue);
      expect(
        () => epub(
          '山雨.epub',
          files,
          sectionPath: 'OEBPS/text/missing.xhtml',
        ),
        throwsFormatException,
      );
    });

    test('epubFromFiles 从磁盘索引读取并解析同一语料', () async {
      final files = epub3Fixture();
      final temp = Directory.systemTemp.createTempSync('leaf-epub-files-');
      addTearDown(() {
        if (temp.existsSync()) temp.deleteSync(recursive: true);
      });
      final entries = <String, int>{};
      var index = 0;
      for (final entry in files.entries) {
        entries[entry.key] = index;
        File('${temp.path}/${index++}').writeAsBytesSync(entry.value);
      }
      final book = epubFromFiles('磁盘之书.epub', temp.path, entries);
      expect(book.title, '山雨与灯火');
      expect(book.toc, hasLength(2));
      expect(book.text, contains('灯火在雨里亮起'));
      // 磁盘模式只在原生侧按需读取封面/图片，不把资源复制进内存书对象。
      expect(book.coverPath, 'OEBPS/images/cover.png');
      expect(book.cover, isNull);
      expect(book.blocks.any((block) => block.imagePath != null), isTrue);
      expect(book.blocks.any((block) => block.image != null), isFalse);
    });

    test('路径穿越、外部链接与编码穿越均被忽略', () {
      final files = epub3Fixture(
        overrides: {
          ..._opfWithExtra(
            '<item id="evil1" href="%2e%2e/secret.xhtml" media-type="application/xhtml+xml"/>'
            '<item id="evil2" href="%2e%2e/%2e%2e/secret.xhtml" media-type="application/xhtml+xml"/>'
            '<item id="evil3" href="http://example.com/secret.xhtml" media-type="application/xhtml+xml"/>'
            '<item id="evil4" href="..\\\\secret.xhtml" media-type="application/xhtml+xml"/>'
            '<item id="evil5" href="file:///etc/passwd" media-type="application/xhtml+xml"/>'
            '<item id="evil6" href="secret%00.xhtml" media-type="application/xhtml+xml"/>',
          ),
          'secret.xhtml': '<html><body><p>绝密内容不得进入正文</p></body></html>',
          'OEBPS/nav.xhtml': '''<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
<body><nav epub:type="toc"><ol>
<li><a href="%2e%2e/%2e%2e/secret.xhtml">穿越链接</a></li>
<li><a href="text/ch1.xhtml">第一章 山雨</a></li>
</ol></nav></body></html>''',
        },
      );
      final book = epub('恶意路径.epub', files);
      expect(book.text, isNot(contains('绝密内容')));
      expect(book.targets.keys.any((key) => key.$1.contains('secret')), isFalse);
      final malicious = book.authoredNavigation.firstWhere(
        (row) => row.label == '穿越链接',
      );
      // 目录项可以保留归档内归一化后的路径，但不得解析到正文目标或宿主文件。
      expect(malicious.offset, isNull);
      expect(malicious.fragment, isEmpty);
      expect(
        book.targets.keys.any(
          (key) => key.$1.contains('secret') || key.$1.contains('etc'),
        ),
        isFalse,
      );
      expect(
        book.authoredNavigation
            .firstWhere((row) => row.label == '第一章 山雨')
            .offset,
        0,
      );
    });

    test('缺失必要文件、畸形 XML 与不支持固定版式均明确失败', () {
      expect(
        () => epub('缺容器.epub', epub3Fixture(remove: {'META-INF/container.xml'})),
        throwsFormatException,
      );
      expect(
        () => epub(
          '缺包清单.epub',
          epub3Fixture(remove: {'OEBPS/content.opf'}),
        ),
        throwsFormatException,
      );
      expect(
        () => epub(
          '坏包清单.epub',
          epub3Fixture(overrides: {'OEBPS/content.opf': '<package><unclosed>'}),
        ),
        throwsFormatException,
      );
      final noSpine = utf8
          .decode(epub3Fixture()['OEBPS/content.opf']!)
          .replaceFirst(RegExp(r'<spine>.*?</spine>', dotAll: true), '');
      expect(
        () => epub(
          '缺阅读顺序.epub',
          epub3Fixture(overrides: {'OEBPS/content.opf': noSpine}),
        ),
        throwsFormatException,
      );
      final dangling = utf8
          .decode(epub3Fixture()['OEBPS/content.opf']!)
          .replaceFirst(
            '<itemref idref="ch2"/>',
            '<itemref idref="missing-id"/>',
          );
      expect(
        () => epub(
          '悬空引用.epub',
          epub3Fixture(overrides: {'OEBPS/content.opf': dangling}),
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('阅读顺序引用不存在'),
          ),
        ),
      );
      final fixed = utf8
          .decode(epub3Fixture()['OEBPS/content.opf']!)
          .replaceFirst(
            '<meta property="dcterms:modified">',
            '<meta property="rendition:layout">pre-paginated</meta>'
                '<meta property="dcterms:modified">',
          );
      expect(
        () => epub(
          '固定版式.epub',
          epub3Fixture(overrides: {'OEBPS/content.opf': fixed}),
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('固定版式'),
          ),
        ),
      );
      expect(
        () => epub(
          '缺章节.epub',
          epub3Fixture(remove: {'OEBPS/text/ch2.xhtml'}),
        ),
        throwsFormatException,
      );
      expect(
        () => epub(
          '外部实体.epub',
          epub3Fixture(
            overrides: {
              'OEBPS/content.opf':
                  '<!DOCTYPE package [<!ENTITY xxe SYSTEM "file:///etc/passwd">]>'
                  '<package>&xxe;</package>',
            },
          ),
        ),
        throwsFormatException,
      );
    });

    test('超限章节与非法 UTF-8 文本被拒绝', () {
      expect(
        () => epub(
          '超大章节.epub',
          epub3Fixture(
            overrides: {
              'OEBPS/text/ch1.xhtml': Uint8List(24 * 1024 * 1024 + 1),
            },
          ),
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('24 MiB'),
          ),
        ),
      );
      expect(
        () => epub(
          '坏编码.epub',
          epub3Fixture(
            overrides: {
              'OEBPS/text/ch1.xhtml': Uint8List.fromList([0xc3, 0x28, 0x00]),
            },
          ),
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('UTF-8'),
          ),
        ),
      );
    });
  });

  group('EPUB 2 解析', () {
    test('解析 NCX 嵌套目录、旧封面声明与正文', () {
      final files = epub2Fixture();
      final book = epub('旧版.epub', files);
      expect(book.title, '旧版之书');
      expect(book.author, '旧版作者');
      expect(book.coverPath, 'OEBPS/images/cover.png');
      expect(book.cover, files['OEBPS/images/cover.png']);
      expect(book.toc.map((row) => row.$2), ['卷一 序章', '卷二 尾声']);
      expect(
        book.authoredNavigation.map((row) => (row.label, row.depth)),
        [('卷一 序章', 0), ('序章小节', 1), ('卷二 尾声', 0)],
      );
      expect(book.text, contains('回到第一章起点'));
      expect(book.targets.containsKey(('OEBPS/text/ch1.xhtml', 'start')), isTrue);
    });

    test('损坏 NCX 不阻塞正文，仍按标题回退目录', () {
      final book = epub(
        '坏目录.epub',
        epub2Fixture(overrides: {'OEBPS/toc.ncx': '<ncx><navMap><broken>'}),
      );
      expect(book.text, contains('山雨欲来'));
      expect(book.toc, isNotEmpty);
      expect(book.toc.map((row) => row.$2), contains('第一章 山雨'));
    });
  });

  group('EPUB 快照', () {
    test('往返保持正文、结构、样式片段、导航与目标', () {
      final source = _diskEpub3();
      final encoded = EpubSnapshot.encode(source);
      final restored = EpubSnapshot.decode(encoded);
      expect(restored.title, source.title);
      expect(restored.author, source.author);
      expect(restored.coverPath, source.coverPath);
      expect(restored.length, source.length);
      expect(restored.text, source.text);
      expect(restored.toc, source.toc);
      expect(restored.chapterStarts, source.chapterStarts);
      expect(restored.blocks.length, source.blocks.length);
      for (var i = 0; i < source.blocks.length; i++) {
        final a = source.blocks[i], b = restored.blocks[i];
        expect(b.text, a.text);
        expect(b.start, a.start);
        expect(b.level, a.level);
        expect(b.imagePath, a.imagePath);
        expect(b.role, a.role);
        expect(b.anchors, a.anchors);
        expect(
          b.runs.map((r) => (r.start, r.end, r.bold, r.italic, r.code, r.ruby)),
          a.runs.map((r) => (r.start, r.end, r.bold, r.italic, r.code, r.ruby)),
        );
        expect(b.links.map((l) => (l.start, l.end, l.href)), a.links.map((l) => (l.start, l.end, l.href)));
      }
      expect(
        restored.authoredNavigation.map((e) => (e.label, e.depth, e.offset, e.href, e.fragment)),
        source.authoredNavigation.map((e) => (e.label, e.depth, e.offset, e.href, e.fragment)),
      );
      expect(restored.targets.length, source.targets.length);
      expect(EpubSnapshot.encode(restored), encoded);
    });

    test('非文件型书籍拒绝编码，损坏或越界快照拒绝解码', () {
      final pdf = Book('扫描件')..pdf = 3;
      expect(() => EpubSnapshot.encode(pdf), throwsFormatException);
      final source = _diskEpub3();
      final raw =
          jsonDecode(utf8.decode(EpubSnapshot.encode(source))) as List;
      List<int> bytes(Object value) =>
          utf8.encode(jsonEncode(value));

      expect(() => EpubSnapshot.decode(Uint8List(0)), throwsFormatException);
      expect(
        () => EpubSnapshot.decode(Uint8List.fromList([0xff, 0xfe])),
        throwsFormatException,
      );
      final wrongVersion = List<dynamic>.of(raw)..[0] = 999;
      expect(
        () => EpubSnapshot.decode(Uint8List.fromList(bytes(wrongVersion))),
        throwsFormatException,
      );
      final wrongLength = List<dynamic>.of(raw)..[4] = (raw[4] as int) + 1;
      expect(
        () => EpubSnapshot.decode(Uint8List.fromList(bytes(wrongLength))),
        throwsFormatException,
      );
      final blocks = (raw[5] as List).map((e) => List<dynamic>.of(e as List)).toList();
      blocks[0][1] = 1;
      final badStart = List<dynamic>.of(raw)..[5] = blocks;
      expect(
        () => EpubSnapshot.decode(Uint8List.fromList(bytes(badStart))),
        throwsFormatException,
      );
      final links = (raw[8] as List).map((e) => List<dynamic>.of(e as List)).toList();
      links.first[0] = -1;
      final badLink = List<dynamic>.of(raw)..[8] = links;
      expect(
        () => EpubSnapshot.decode(Uint8List.fromList(bytes(badLink))),
        throwsFormatException,
      );
    });
  });
}
