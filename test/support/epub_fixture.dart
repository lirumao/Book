import 'dart:convert';
import 'dart:typed_data';

/// 可长期复用的内存 EPUB 语料构造器。
///
/// 默认语料体积很小，覆盖中文、特殊字符、嵌套目录、插图、封面、CSS、
/// EPUB 3 导航与 EPUB 2 NCX；通过 [overrides] / [remove] 注入异常样本。
Map<String, Uint8List> _materialize(
  Map<String, Object> base, {
  Map<String, Object> overrides = const {},
  Set<String> remove = const {},
}) {
  final result = <String, Uint8List>{};
  for (final entry in {...base, ...overrides}.entries) {
    if (remove.contains(entry.key)) continue;
    final value = entry.value;
    result[entry.key] = switch (value) {
      Uint8List bytes => bytes,
      List<int> bytes => Uint8List.fromList(bytes),
      String text => Uint8List.fromList(utf8.encode(text)),
      _ => throw ArgumentError.value(value, entry.key, 'unsupported fixture'),
    };
  }
  return result;
}

const _container = '''<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>
''';

const _epub3Chapter1 = '''<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml">
<head><title>第一章 山雨</title><link rel="stylesheet" href="../styles/book.css"/></head>
<body>
  <h1 id="start">第一章 山雨</h1>
  <p>山雨欲来，风满楼。“引号”、破折号——以及省略号……都在这里。</p>
  <p>特殊符号：&lt;tag&gt; &amp; 100% &#160; 与生僻字 𠀀。</p>
</body>
</html>
''';

const _epub3Chapter2 = '''<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml">
<head><title>第二章 灯火</title><link rel="stylesheet" href="../styles/book.css"/></head>
<body>
  <h1>第二章 灯火</h1>
  <p>灯火在雨里亮起，像一行没有标点的长句。</p>
  <figure><img src="../images/pic.png" alt="雨夜灯火"/><figcaption>插图说明</figcaption></figure>
  <p><strong>粗体</strong>与<em>斜体</em>及<code>代码</code>、<ruby>汉<rt>han</rt></ruby>。</p>
  <p>回到<a href="ch1.xhtml#start">第一章起点</a>，最后一页收束整段旅程。</p>
</body>
</html>
''';

const _epub3Nav = '''<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
<body>
  <nav epub:type="toc">
    <ol>
      <li><a href="text/ch1.xhtml">第一章 山雨</a>
        <ol><li><a href="text/ch1.xhtml#start">章节起点</a></li></ol>
      </li>
      <li><a href="text/ch2.xhtml">第二章 灯火</a></li>
    </ol>
  </nav>
</body>
</html>
''';

const _epub2Ncx = '''<?xml version="1.0" encoding="UTF-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
  <head><meta name="dtb:uid" content="urn:book:test"/></head>
  <docTitle><text>旧版之书</text></docTitle>
  <navMap>
    <navPoint id="p1" playOrder="1">
      <navLabel><text>卷一 序章</text></navLabel>
      <content src="text/ch1.xhtml"/>
      <navPoint id="p1a" playOrder="2">
        <navLabel><text>序章小节</text></navLabel>
        <content src="text/ch1.xhtml#start"/>
      </navPoint>
    </navPoint>
    <navPoint id="p2" playOrder="3">
      <navLabel><text>卷二 尾声</text></navLabel>
      <content src="text/ch2.xhtml"/>
    </navPoint>
  </navMap>
</ncx>
''';

Map<String, Object> _epub3Base() => {
  'mimetype': 'application/epub+zip',
  'META-INF/container.xml': _container,
  'OEBPS/content.opf': '''<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="uid">urn:book:epub3-test</dc:identifier>
    <dc:title>山雨与灯火</dc:title>
    <dc:creator>测试作者</dc:creator>
    <dc:language>zh-CN</dc:language>
    <meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>
  </metadata>
  <manifest>
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="css" href="styles/book.css" media-type="text/css"/>
    <item id="cover" href="images/cover.png" media-type="image/png" properties="cover-image"/>
    <item id="pic" href="images/pic.png" media-type="image/png"/>
    <item id="ch1" href="text/ch1.xhtml" media-type="application/xhtml+xml"/>
    <item id="ch2" href="text/ch2.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine>
    <itemref idref="ch1"/>
    <itemref idref="ch2"/>
  </spine>
</package>
''',
  'OEBPS/nav.xhtml': _epub3Nav,
  'OEBPS/text/ch1.xhtml': _epub3Chapter1,
  'OEBPS/text/ch2.xhtml': _epub3Chapter2,
  'OEBPS/styles/book.css': 'h1 { text-align: center; } p { text-indent: 2em; }',
  'OEBPS/images/pic.png': [0x89, 0x50, 0x4e, 0x47, 1, 2, 3, 4],
  'OEBPS/images/cover.png': [0x89, 0x50, 0x4e, 0x47, 9, 8, 7, 6],
};

Map<String, Object> _epub2Base() => {
  'mimetype': 'application/epub+zip',
  'META-INF/container.xml': _container,
  'OEBPS/content.opf': '''<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="uid">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="uid">urn:book:epub2-test</dc:identifier>
    <dc:title>旧版之书</dc:title>
    <dc:creator>旧版作者</dc:creator>
    <meta name="cover" content="cover-img"/>
  </metadata>
  <manifest>
    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
    <item id="css" href="styles/book.css" media-type="text/css"/>
    <item id="cover-img" href="images/cover.png" media-type="image/png"/>
    <item id="pic" href="images/pic.png" media-type="image/png"/>
    <item id="ch1" href="text/ch1.xhtml" media-type="application/xhtml+xml"/>
    <item id="ch2" href="text/ch2.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine toc="ncx">
    <itemref idref="ch1"/>
    <itemref idref="ch2"/>
  </spine>
</package>
''',
  'OEBPS/toc.ncx': _epub2Ncx,
  'OEBPS/text/ch1.xhtml': _epub3Chapter1,
  'OEBPS/text/ch2.xhtml': _epub3Chapter2,
  'OEBPS/styles/book.css': 'p { margin: 0; }',
  'OEBPS/images/pic.png': [0x89, 0x50, 0x4e, 0x47, 1, 2, 3, 4],
  'OEBPS/images/cover.png': [0x89, 0x50, 0x4e, 0x47, 9, 8, 7, 6],
};

Map<String, Uint8List> epub3Fixture({
  Map<String, Object> overrides = const {},
  Set<String> remove = const {},
}) => _materialize(_epub3Base(), overrides: overrides, remove: remove);

Map<String, Uint8List> epub2Fixture({
  Map<String, Object> overrides = const {},
  Set<String> remove = const {},
}) => _materialize(_epub2Base(), overrides: overrides, remove: remove);
