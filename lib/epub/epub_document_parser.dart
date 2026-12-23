part of '../engine.dart';

class _EpubDocument {
  _EpubDocument(
    String name,
    this.files, {
    this.metrics,
    this.firstLinearOnly = false,
    this.sectionPath,
  }) : book = Book(name);
  final bool firstLinearOnly;
  final String? sectionPath;
  bool get _partial => firstLinearOnly || sectionPath != null;
  final EpubReadMetrics? metrics;
  final _EpubFiles files;
  final Book book;
  final _xml = <String, XmlDocument>{};
  final _pending = <(BookLink, BookLink, _Location?)>[];
  final _referencedNotes = <String, Set<String>>{};
  bool _knownNote(_Location d) =>
      _referencedNotes[d.$1]?.contains(d.$2) ?? false;
  final _notes = <_Location, String>{};
  final _noteLinks = <_Location, List<(String, _Location)>>{};
  final _secondary = <String>{};
  final _stylesheets = <String, String>{};

  String _load(String path) {
    final bytes = files.read(path);
    if (bytes == null) throw FormatException('缺少章节资源 $path');
    if (bytes.length > 24 * 1024 * 1024) {
      throw FormatException('单个正文资源超过 24 MiB：$path');
    }
    final unitBom =
        bytes.length >= 2 &&
        ((bytes[0] == 0xff && bytes[1] == 0xfe) ||
            (bytes[0] == 0xfe && bytes[1] == 0xff));
    // Some EPUB 2 exporters write UTF-16 XHTML without a BOM. XML's
    // initial markup byte pattern is sufficient to determine byte order.
    final be =
        bytes.length >= 4 &&
        bytes[0] == 0 &&
        bytes[1] == 60 &&
        bytes[2] == 0 &&
        bytes[3] != 0;
    final le =
        bytes.length >= 4 &&
        bytes[0] == 60 &&
        bytes[1] == 0 &&
        bytes[2] != 0 &&
        bytes[3] == 0;
    if (unitBom || be || le) {
      if (bytes.length.isOdd) throw FormatException('UTF-16 文档损坏：$path');
      final start = unitBom ? 2 : 0;
      final source = ByteData.sublistView(bytes, start);
      final endian = (unitBom ? bytes[0] == 0xff : le)
          ? Endian.little
          : Endian.big;
      final utf16 = Uint16List((bytes.length - start) ~/ 2);
      for (var i = 0; i < utf16.length; i++) {
        utf16[i] = source.getUint16(i * 2, endian);
      }
      return String.fromCharCodes(utf16);
    }
    try {
      return utf8.decode(bytes);
    } on FormatException {
      throw FormatException('正文不是有效的 UTF-8 或带标记的 UTF-16：$path');
    }
  }

  XmlDocument _readXml(String p) => _xml.putIfAbsent(p, () {
    final s = _load(p);
    if (RegExp(r'<!ENTITY\b', caseSensitive: false).hasMatch(s)) {
      throw const FormatException('不支持自定义 XML 实体');
    }
    return XmlDocument.parse(s);
  });

  Iterable<XmlElement> _tags(XmlNode x, String tag) =>
      x.descendants.whereType<XmlElement>().where((e) => e.name.local == tag);

  (html.Document, int) _readHtml(String path) {
    if (metrics != null) metrics!.htmlParses++;
    final doc = html_parser.parse(_load(path));
    final pending = <(html.Node, int)>[(doc, 0)];
    var count = 0;
    while (pending.isNotEmpty) {
      final (node, depth) = pending.removeLast();
      if (depth > 100 || ++count > 240000) {
        throw FormatException('章节结构过深或节点过多：$path');
      }
      for (final child in node.nodes) {
        pending.add((child, depth + 1));
      }
    }
    return (doc, count);
  }

  Book read() {
    try {
      return _read();
    } on XmlParserException catch (e) {
      throw FormatException('EPUB 包清单损坏：${e.message}');
    } on XmlTagException catch (e) {
      throw FormatException('EPUB 包清单损坏：${e.message}');
    }
  }

  /// This reader paginates reflowable content, not EPUB page viewports.
  /// See EPUB 3.3 § rendition:layout and its spine overrides.
  void _checkRendition(XmlDocument opf, XmlElement spine) {
    final metadata = _tags(opf, 'metadata').firstOrNull;
    final meta =
        metadata?.childElements.where((el) => el.name.local == 'meta') ??
        const <XmlElement>[];
    final layout = meta
        .where(
          (el) =>
              el.getAttribute('property') == 'rendition:layout' &&
              el.getAttribute('refines') == null,
        )
        .firstOrNull
        ?.innerText
        .trim();
    // Older fixed-layout books use the de facto OPF fixed-layout flag.
    final globalFixed =
        layout == 'pre-paginated' ||
        (layout == null &&
            meta.any(
              (el) =>
                  el.getAttribute('name') == 'fixed-layout' &&
                  el.getAttribute('content')?.trim() == 'true',
            ));
    for (final ref in spine.childElements) {
      if (ref.name.local != 'itemref' || ref.getAttribute('linear') == 'no') {
        continue;
      }
      final properties = (ref.getAttribute('properties') ?? '').split(_spaces);
      if (properties.contains('rendition:layout-pre-paginated') ||
          (globalFixed &&
              !properties.contains('rendition:layout-reflowable'))) {
        throw const FormatException('此书使用固定版式 EPUB，当前版本暂不支持。可导入 PDF 版本。');
      }
    }
  }

  Book _read() {
    final root = _tags(
      _readXml('META-INF/container.xml'),
      'rootfile',
    ).firstOrNull?.getAttribute('full-path');
    if (root == null || root.isEmpty) {
      throw const FormatException('缺少 EPUB 包清单');
    }
    final path = files.containsKey(root) ? root : _resolve('root', root)?.$1;
    if (path == null) throw const FormatException('缺少 EPUB 包清单');
    final opf = _readXml(path);
    final spine = _tags(opf, 'spine').firstOrNull;
    if (spine == null) throw const FormatException('缺少 EPUB 阅读顺序');
    _checkRendition(opf, spine);
    String? first(String k) => _tags(opf, k).firstOrNull?.innerText.trim();
    book.title = first('title') ?? book.title;
    if (book.title.isEmpty) book.title = path;
    book.author = first('creator') ?? '';
    final items = <String, (String path, String mediaType, String? fallback)>{};
    final coverId = _tags(opf, 'meta')
        .where((e) => e.getAttribute('name') == 'cover')
        .firstOrNull
        ?.getAttribute('content');
    String? navigation;
    for (final el in _tags(opf, 'item')) {
      final id = el.getAttribute('id');
      final target = _resolve(path, el.getAttribute('href') ?? '');
      if (id == null || target == null) continue;
      final file = target.$1;
      final kind = el.getAttribute('media-type') ?? '';
      items[id] = (file, kind.toLowerCase(), el.getAttribute('fallback'));
      final properties = (el.getAttribute('properties') ?? '').split(_spaces);
      if (id == coverId || properties.contains('cover-image')) {
        book.coverPath = file;
        book.cover = files.memory[file];
      }
      if (properties.contains('nav')) navigation = file;
      if (_htmlMedia(file, kind.toLowerCase())) {
        _secondary.add(file);
      }
    }

    final visited = <String>{};
    for (final ref in _tags(spine, 'itemref')) {
      if (ref.getAttribute('linear') == 'no') continue;
      final entry = items[ref.getAttribute('idref')];
      if (entry == null) {
        if (sectionPath != null) continue;
        throw const FormatException('EPUB 阅读顺序引用不存在');
      }
      var file = entry.$1, current = entry;
      final walked = <String>{};
      while ((!_htmlMedia(current.$1, current.$2) ||
              !files.containsKey(current.$1)) &&
          current.$3 != null &&
          walked.length < 64 &&
          walked.add(current.$3!)) {
        final next = items[current.$3];
        if (next == null) break;
        current = next;
        if (_htmlMedia(current.$1, current.$2) &&
            files.containsKey(current.$1)) {
          file = current.$1;
          break;
        }
      }
      if (sectionPath != null && sectionPath != file) continue;
      if (!visited.add(file)) continue;
      final before = book.length, tocBefore = book.toc.length;
      final (doc, nodeCount) = _readHtml(file);
      var title = doc.querySelector('title')?.text.trim() ?? '';
      if (title.isEmpty) title = '第 ${tocBefore + 1} 节';
      _EpubFlow(this, file, doc, nodeCount).parse();
      final known = _referencedNotes[file];
      if (known != null) _extractAnchoredNotes(file, doc, known);
      if (book.length != before) {
        book.targets[(file, '')] = BookTarget(file, '', before);
        if (book.toc.length == tocBefore) book.toc.add((before, title));
      }
      if (_partial) break;
    }

    if (sectionPath != null && !visited.contains(sectionPath)) {
      throw const FormatException('找不到 EPUB 目标章节');
    }

    // Read only the files that actually hold referenced notes. Revisiting a
    // linear chapter lets legacy (untyped) notes retain their exact DOM
    // paragraph and hyperlinks, rather than copying the reader's flat text.
    final unresolved = <_Location>{
      for (final (_, _, destination) in _pending)
        if (destination != null &&
            (!firstLinearOnly || visited.contains(destination.$1)) &&
            ((!visited.contains(destination.$1) &&
                    _secondary.contains(destination.$1)) ||
                (_knownNote(destination) &&
                    !_notes.containsKey(destination) &&
                    visited.contains(destination.$1))))
          destination,
    };
    final byFile = <String, Set<String>>{};
    for (final (file, fragment) in unresolved) {
      (byFile[file] ??= {}).add(fragment);
    }
    for (final entry in byFile.entries) {
      if (!files.containsKey(entry.key)) continue;
      final (doc, _) = _readHtml(entry.key);
      _extractAnchoredNotes(entry.key, doc, entry.value);
    }

    final blockStarts = _referencedNotes.isEmpty
        ? const <int>[]
        : book.blocks.map((block) => block.start).toList(growable: false);
    for (final (local, absolute, destination) in _pending) {
      if (destination == null) continue;
      final stored = book.targets[destination];
      var note = _notes[destination];
      if (note == null &&
          stored?.position != null &&
          _knownNote(destination) &&
          blockStarts.isNotEmpty) {
        final index = book.pageAt(blockStarts, stored!.position!);
        final block = book.blocks[index];
        final localStart = (stored.position! - block.start).clamp(
          0,
          block.text.length,
        );
        final content = block.text.substring(localStart).trim();
        if (content.isNotEmpty && block.imagePath == null) {
          note = content.characters.take(4000).toString();
        }
      }
      final isFootnote = _knownNote(destination) || note != null;
      if (stored != null || isFootnote) {
        local.target = absolute.target = BookTarget(
          destination.$1,
          destination.$2,
          stored?.position,
          note: note,
          isFootnote: isFootnote,
          noteLinks: [
            for (final (label, dest)
                in _noteLinks[destination] ?? const <(String, _Location)>[])
              if (book.targets[dest] != null || _notes[dest] != null)
                (
                  label,
                  BookTarget(
                    dest.$1,
                    dest.$2,
                    book.targets[dest]?.position,
                    note: _notes[dest],
                  ),
                ),
          ],
        );
      }
    }
    final ranks = _readToc(navigation, items[spine.getAttribute('toc')]?.$1);
    _refineHeadings(ranks);
    return book.finish();
  }

  void _extractAnchoredNotes(String file, html.Document doc, Set<String> ids) {
    final body = doc.body;
    if (body == null) return;
    if (ids.contains('') && !_notes.containsKey((file, '')))
      _saveNote((file, ''), body);
    for (final el in body.querySelectorAll('[id], [name]')) {
      final id = el.id.isNotEmpty ? el.id : el.attributes['name'];
      if (id != null && ids.contains(id) && !_notes.containsKey((file, id))) {
        _saveAnchoredNote((file, id), el);
      }
    }
  }

  void _saveAnchoredNote(_Location target, html.Element anchor) {
    const paragraphTags = {
      'p',
      'li',
      'dd',
      'dt',
      'blockquote',
      'figcaption',
      'td',
    };
    if (anchor.nodes.isEmpty && !paragraphTags.contains(anchor.localName)) {
      // EPUB 2 commonly uses an empty <a name="..."/> before the note.
      for (final next
          in anchor.parentNode?.nodes.skipWhile((n) => n != anchor).skip(1) ??
              const <html.Node>[]) {
        if (next is html.Text && next.data.trim().isEmpty) continue;
        if (next is html.Element && paragraphTags.contains(next.localName)) {
          _saveNote(target, next);
          return;
        }
        break;
      }
    }
    if (!paragraphTags.contains(anchor.localName) &&
        !_structure.contains(anchor.localName)) {
      var parent = anchor.parent;
      while (parent != null && !_structure.contains(parent.localName)) {
        parent = parent.parent;
      }
      if (parent != null && paragraphTags.contains(parent.localName)) {
        _saveNote(target, parent, startAt: anchor);
        return;
      }
    }
    _saveNote(target, anchor);
  }

  void _saveNote(_Location target, html.Element el, {html.Element? startAt}) {
    final out = StringBuffer();
    final links = <(String, _Location)>[];
    var reached = startAt == null;
    void visit(html.Node node, int depth) {
      if (depth > 100 || out.length > 8192) return;
      if (node == startAt) reached = true;
      if (node is html.Text) {
        if (reached) out.write(node.data);
        return;
      }
      if (node is! html.Element) return;
      final tag = node.localName;
      if (_discarded.contains(tag) ||
          _tokens(node, 'epub:type').contains('backlink') ||
          _tokens(node, 'role').contains('doc-backlink'))
        return;
      final href = node.attributes['href'];
      if (reached && tag == 'a' && href != null && links.length < 24) {
        final dest = _resolve(target.$1, href);
        final label = node.text.replaceAll(_spaces, ' ').trim();
        if (dest != null && dest != target && label.isNotEmpty) {
          links.add((label.characters.take(60).toString(), dest));
        }
      }
      if (tag == 'br' || _structure.contains(tag)) out.write('\n');
      for (final child in node.nodes) {
        if (out.length > 8192) break;
        visit(child, depth + 1);
      }
      if (_structure.contains(tag)) out.write('\n');
    }

    visit(el, 0);
    final text = out
        .toString()
        .split('\n')
        .map((s) => s.replaceAll(_spaces, ' ').trim())
        .where((s) => s.isNotEmpty)
        .join('\n');
    if (text.isNotEmpty) {
      _notes.putIfAbsent(target, () => text.characters.take(4000).toString());
      _noteLinks.putIfAbsent(target, () => links);
    }
  }

  static final _titleWhitespace = RegExp(r'[\s\u3000]+');
  static final _sentencePunctuation = RegExp(r'[。！？?!；;]');

  void _refineHeadings(Map<int, int> ranks) {
    final spineStarts = {
      for (final e in book.targets.entries)
        if (e.key.$2.isEmpty && e.value.position != null) e.value.position!,
    };
    final labels = Map<int, String>.fromEntries(
      book.toc.map((entry) => MapEntry(entry.$1, entry.$2)),
    );
    final subtitleStarts = <int>{};
    for (var i = 0; i < book.blocks.length; i++) {
      final block = book.blocks[i], rank = ranks[block.start];
      var current = block;
      final label = rank == null
          ? null
          : labels[block.start]?.replaceAll(_titleWhitespace, '');
      // EPUB 2 often declares chapter titles as plain paragraphs. A matching
      // TOC entry at the exact block boundary is stronger than font or length.
      if (block.prose && rank != null && label != null && label.length <= 80) {
        final firstLine = block.text.split('\n').first;
        if (firstLine.replaceAll(_titleWhitespace, '') == label &&
            !_sentencePunctuation.hasMatch(firstLine) &&
            (!block.text.contains('\n') ||
                Block.looksLikeRomanSubtitle(
                  firstLine,
                  block.text.substring(firstLine.length + 1),
                ))) {
          current = block.withHeading(rank);
        }
      } else if (rank == 1 &&
          block.level > 1 &&
          label != null &&
          block.text.split('\n').first.replaceAll(_titleWhitespace, '') ==
              label) {
        current = block.withHeading(1);
      }
      if (rank == null &&
          current.level > 1 &&
          spineStarts.contains(block.start)) {
        current = block.withHeading(1);
        book.chapterStarts.add(block.start);
      }
      final prev = i == 0 ? null : book.blocks[i - 1];
      if (prev != null &&
          prev.level > 0 &&
          rank == null &&
          !spineStarts.contains(block.start) &&
          block.imagePath == null &&
          (block.prose || block.level > 0 || block.role == 'subtitle') &&
          (block.role == 'subtitle' ||
              Block.looksLikeRomanSubtitle(prev.text, block.text))) {
        current = block.withHeading(0, role: 'subtitle');
        subtitleStarts.add(block.start);
        book.chapterStarts.remove(block.start);
      }
      book.blocks[i] = current;
    }
    if (subtitleStarts.isNotEmpty) {
      book.toc.removeWhere((entry) => subtitleStarts.contains(entry.$1));
    }
  }

  ChapterEntry _chapterEntry(
    String file,
    String? href,
    String title,
    int depth,
  ) {
    final destination = href == null ? null : _resolve(file, href);
    final label = title.replaceAll(_spaces, ' ').trim();
    return ChapterEntry(
      label.isEmpty ? '未命名目录项' : label.characters.take(512).toString(),
      depth,
      destination == null ? null : book.targets[destination]?.position,
      href: destination?.$1,
      fragment: destination?.$2,
    );
  }

  List<ChapterEntry> _htmlNavigation(String path, html.Element nav) {
    final entries = <ChapterEntry>[];
    void walk(html.Element list, int depth) {
      if (depth > maxChapterDepth || entries.length >= maxChapterEntries)
        return;
      for (final li in list.children.where((x) => x.localName == 'li')) {
        if (entries.length >= maxChapterEntries) break;
        final name = li.children
            .where((x) => x.localName == 'a' || x.localName == 'span')
            .firstOrNull;
        var title = name?.text.trim() ?? '';
        if (title.isEmpty && name != null) {
          title =
              name.querySelector('img[alt]')?.attributes['alt']?.trim() ?? '';
          if (title.isEmpty) title = name.attributes['title']?.trim() ?? '';
          if (title.isEmpty)
            title = name.attributes['aria-label']?.trim() ?? '';
        }
        entries.add(
          _chapterEntry(path, name?.attributes['href'], title, depth),
        );
        for (final nested in li.children.where((x) => x.localName == 'ol')) {
          walk(nested, depth + 1);
        }
      }
    }

    final list = nav.children.where((x) => x.localName == 'ol').firstOrNull;
    if (list != null) walk(list, 0);
    return entries;
  }

  List<ChapterEntry> _ncxNavigation(String path, XmlDocument doc) {
    final entries = <ChapterEntry>[];
    void walk(XmlElement parent, int depth) {
      if (depth > maxChapterDepth || entries.length >= maxChapterEntries)
        return;
      for (final point in parent.childElements.where(
        (x) => x.name.local == 'navPoint',
      )) {
        if (entries.length >= maxChapterEntries) break;
        final parts = point.childElements;
        final target = parts
            .where((x) => x.name.local == 'content')
            .firstOrNull;
        final name = parts.where((x) => x.name.local == 'navLabel').firstOrNull;
        entries.add(
          _chapterEntry(
            path,
            target?.getAttribute('src'),
            name?.innerText ?? '',
            depth,
          ),
        );
        walk(point, depth + 1);
      }
    }

    final map = _tags(doc, 'navMap').firstOrNull;
    if (map != null) walk(map, 0);
    return entries;
  }

  Map<int, int> _readToc(String? nav, String? ncx) {
    final toc = <(int, String)>[];
    final seen = <int>{};
    final ranks = <int, int>{};
    final _blockStarts = book.blocks.map((b) => b.start).toSet();
    void add(String file, String? href, String title, {required bool chapter}) {
      if (href == null || title.trim().isEmpty) return;
      final pos = book.targets[_resolve(file, href)]?.position;
      if (pos != null) {
        if (seen.add(pos)) {
          toc.add((pos, title.trim()));
          ranks[pos] = chapter ? 1 : 2;
        }
        // Do not split an ordinary paragraph at an inline navigation anchor.
        if (chapter) {
          final index = _blockStarts.contains(pos) ? pos : null;
          if (index != null) book.chapterStarts.add(index);
        }
      }
    }

    if (nav != null && files.containsKey(nav)) {
      try {
        final (doc, _) = _readHtml(nav);
        final el = doc
            .querySelectorAll('nav')
            .where(
              (e) =>
                  _tokens(e, 'epub:type').contains('toc') ||
                  _tokens(e, 'role').contains('doc-toc'),
            )
            .firstOrNull;
        if (el != null) {
          final authored = _htmlNavigation(nav, el);
          if (authored.any(
            (e) => e.offset != null || (_partial && e.href != null),
          ))
            book.authoredNavigation = authored;
        }
        for (final a
            in el?.querySelectorAll('a[href]') ?? const <html.Element>[]) {
          var depth = 0;
          for (
            var parent = a.parent;
            parent != null && parent != el;
            parent = parent.parent
          ) {
            if (parent.localName == 'li') depth++;
          }
          add(nav, a.attributes['href'], a.text, chapter: depth <= 1);
        }
      } on FormatException {
        // Broken EPUB 3 navigation can fall back to NCX or heading TOC.
      }
    }
    if (toc.isEmpty && ncx != null && files.containsKey(ncx)) {
      try {
        final doc = _readXml(ncx);
        if (book.authoredNavigation.isEmpty) {
          final authored = _ncxNavigation(ncx, doc);
          if (authored.any(
            (e) => e.offset != null || (_partial && e.href != null),
          ))
            book.authoredNavigation = authored;
        }
        for (final point in _tags(doc, 'navPoint')) {
          final links = point.childElements;
          add(
            ncx,
            links
                .where((e) => e.name.local == 'content')
                .firstOrNull
                ?.getAttribute('src'),
            links
                    .where((e) => e.name.local == 'navLabel')
                    .firstOrNull
                    ?.innerText ??
                '',
            chapter: point.parentElement?.name.local != 'navPoint',
          );
        }
      } on XmlException {
        // Navigation is optional; retain heading-derived TOC.
      } on FormatException {
        // A bad legacy TOC encoding cannot discard readable chapters.
      }
    }
    if (toc.isNotEmpty) book.toc = toc..sort((a, b) => a.$1.compareTo(b.$1));
    return ranks;
  }
}

bool _htmlMedia(String path, String type) =>
    type == 'application/xhtml+xml' ||
    type == 'text/html' ||
    const ['.xhtml', '.html', '.htm'].any(path.toLowerCase().endsWith);

Set<String> _tokens(html.Element e, String attr) =>
    (e.attributes[attr] ?? '').trim().split(_spaces).toSet();

