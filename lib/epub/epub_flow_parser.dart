part of '../engine.dart';

typedef _LinkContext = ({String href, bool noteref});

class _Slice<T> {
  _Slice(this.start, this.end, this.value);
  final int start;
  int end;
  final T value;
}

class _EpubFlow {
  _EpubFlow(this.source, this.path, this.doc, int nodeCount)
    : _css = _documentStyles(source, path, doc, nodeCount);
  final _EpubDocument source;
  final String path;
  final html.Document doc;
  final Map<html.Element, Map<String, String>> _css;
  Book get book => source.book;
  final _anchors = <String, int>{};
  _FlowStyle _style = const _FlowStyle();
  String _role = 'p';
  int _level = 0;
  final _buffer = StringBuffer();
  final _ranges = <_Slice<_Style>>[];
  final _links = <_Slice<_LinkContext>>[];
  bool _gap = false;
  _Style _gapMark = _unmarked;
  _LinkContext? _gapLink;
  bool _broken = false;
  String _tail = '';

  void _segment<T>(List<_Slice<T>> list, int a, int z, T value) {
    if (list.isNotEmpty && list.last.end == a && list.last.value == value) {
      list.last.end = z;
    } else {
      list.add(_Slice(a, z, value));
    }
  }

  void _write(String value, _Style mark, _LinkContext? link) {
    if (value.isEmpty) return;
    final start = _buffer.length;
    if (book.length + start + value.length > decodedBookUnits) {
      throw const FormatException('解码后的正文超过 3200 万个字符单位；请将超长正文分卷');
    }
    _buffer.write(value);
    _tail = value[value.length - 1];
    if (mark != _unmarked) _segment(_ranges, start, _buffer.length, mark);
    if (link != null) _segment(_links, start, _buffer.length, link);
  }

  void _inline(String text, _FlowStyle style, _LinkContext? link) {
    final value = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final white = style.whitespace;
    if (white == 'pre' || white == 'pre-wrap' || white == 'break-spaces') {
      _write(value, style.inline, link);
      return;
    }
    void word(String word) {
      if (word.isEmpty) return;
      if (_gap &&
          _buffer.isNotEmpty &&
          _tail != '\n' &&
          !(_broken && _cjk.hasMatch(_tail) && _cjk.hasMatch(word[0]))) {
        _write(' ', _gapMark, _gapLink);
      }
      _gap = false;
      _broken = false;
      _write(word, style.inline, link);
    }

    var last = 0;
    for (final span in _spaces.allMatches(value)) {
      word(value.substring(last, span.start));
      final space = span[0]!;
      if (white == 'pre-line' && space.contains('\n')) {
        _write('\n' * '\n'.allMatches(space).length, style.inline, link);
        _gap = false;
        _broken = false;
      } else {
        if (!_gap) {
          _gapMark = style.inline;
          _gapLink = link;
        }
        _gap = true;
        _broken = _broken || _line.hasMatch(space);
      }
      last = span.end;
    }
    word(value.substring(last));
  }

  void _flush({String? media}) {
    final text = media == null ? _buffer.toString() : '\uFFFC';
    _buffer.clear();
    _gap = false;
    _broken = false;
    _tail = '';
    if (_nonTextSpace.hasMatch(text)) {
      _ranges.clear();
      _links.clear();
      return;
    }
    final absolute = book.length;
    final links = <BookLink>[];
    for (final x in _links) {
      final here = BookLink(x.start, x.end, x.value.href);
      final global = BookLink(
        absolute + x.start,
        absolute + x.end,
        x.value.href,
      );
      final where = _resolve(path, x.value.href);
      links.add(here);
      book.links.add(global);
      source._pending.add((here, global, where));
      if (x.value.noteref && where != null)
        (source._referencedNotes[where.$1] ??= {}).add(where.$2);
    }
    final visible = book.addBlock(
      text,
      image: media == null ? null : source.files.memory[media],
      imagePath: media,
      level: media == null ? _level : -1,
      role: media == null ? _role : 'image',
      alignment: _style.alignment,
      indentEm: _style.indent,
      anchors: _anchors.isEmpty ? const {} : Map.unmodifiable(_anchors),
      runs: _ranges.isEmpty
          ? const []
          : [
              for (final r in _ranges)
                InlineRun(
                  r.start,
                  r.end,
                  bold: r.value.bold,
                  italic: r.value.italic,
                  underline: r.value.underline,
                  code: r.value.code,
                  subscript: r.value.subscript,
                  superscript: r.value.superscript,
                  ruby: r.value.ruby,
                ),
            ],
      links: links.isEmpty ? const [] : links,
    );
    if (visible) {
      for (final e in _anchors.entries) {
        source.book.targets.putIfAbsent((
          path,
          e.key,
        ), () => BookTarget(path, e.key, absolute + min(e.value, text.length)));
      }
      _anchors.clear();
    }
    _ranges.clear();
    _links.clear();
  }

  void parse() {
    final start = book.length;
    final body = doc.body;
    if (body != null) _visit(body, const _FlowStyle(), null, 0);
    _flush();
    if (book.length > start) {
      for (final key in _anchors.keys) {
        final position = book.length - 1;
        book.targets.putIfAbsent((
          path,
          key,
        ), () => BookTarget(path, key, position));
      }
    }
  }

  void _visit(
    html.Node node,
    _FlowStyle inherited,
    _LinkContext? active,
    int depth,
  ) {
    if (depth > 100) throw const FormatException('章节结构过深');
    if (node is html.Text) {
      _inline(node.data, inherited, active);
      return;
    }
    if (node is! html.Element) return;
    final tag = node.localName ?? '';
    if (_discarded.contains(tag) || tag == 'rt' || tag == 'rp' || tag == 'rtc')
      return;
    final properties = {
      ...?_css[node],
      ..._declarations(node.attributes['style'] ?? ''),
      if (node.attributes['align'] != null)
        'text-align': node.attributes['align']!,
    };

    final id = node.id.isNotEmpty
        ? node.id
        : (tag == 'a' ? node.attributes['name'] : null);
    final kinds = {
      _tokens(node, 'epub:type'),
      _tokens(node, 'role'),
    }.expand((x) => x).toSet();
    final note = const {
      'footnote',
      'endnote',
      'rearnote',
      'doc-footnote',
      'doc-endnote',
    }.any(kinds.contains);
    if (id != null && note) source._saveNote((path, id), node);
    if (node.attributes.containsKey('hidden') ||
        properties['display'] == 'none' ||
        properties['visibility'] == 'hidden')
      return;

    final here = inherited.apply(
      tag,
      properties,
      ruby: tag == 'ruby'
          ? node
                .querySelectorAll('rt')
                .map((r) => r.text.trim())
                .where((s) => s.isNotEmpty)
                .join(' · ')
          : null,
    );
    final definition = tag == 'a' ? node.attributes['href'] : null;
    final link = definition != null
        ? (
            href: definition,
            noteref:
                kinds.contains('noteref') ||
                kinds.contains('doc-noteref') ||
                (!kinds.contains('backlink') &&
                    !kinds.contains('doc-backlink') &&
                    _looksLikeNote(path, definition, node)),
          )
        : active;
    final titleClass =
        const {'p', 'div', 'header'}.contains(tag) &&
        node.classes.any(
          const {'chapter-title', 'chaptertitle', 'chapter_title'}.contains,
        );
    final semanticHeading =
        kinds.contains('heading') || kinds.contains('title') || titleClass;
    final subtitle =
        kinds.contains('subtitle') ||
        kinds.contains('doc-subtitle') ||
        (const {'p', 'div'}.contains(tag) &&
            node.classes.any(
              const {'chapter-subtitle', 'chapter_subtitle'}.contains,
            ));
    final rawRank = int.tryParse(node.attributes['aria-level'] ?? '');
    final image = tag == 'img' || tag == 'image';
    final split =
        image ||
        semanticHeading ||
        subtitle ||
        _dense.contains(tag) ||
        _structure.contains(tag) ||
        const {
          'block',
          'table',
          'list-item',
          'flex',
          'grid',
        }.contains(here.display);
    final outer = (_role, _level, _style);
    if (split) {
      _flush();
      _style = here;
      _level = subtitle
          ? 0
          : _dense.contains(tag)
          ? int.parse(tag[1])
          : semanticHeading
          ? (rawRank ?? (kinds.contains('title') || titleClass ? 1 : 2)).clamp(
              1,
              6,
            )
          : tag == 'figcaption'
          ? -2
          : 0;
      _role = _level > 0
          ? 'heading'
          : subtitle
          ? 'subtitle'
          : (const {'div', 'section', 'main', 'article', 'body'}.contains(tag)
                ? 'p'
                : tag);
    } else if (tag == 'body') {
      _style = here;
    }

    if (id != null && id.isNotEmpty)
      _anchors.putIfAbsent(id, () => _buffer.length);
    if (tag == 'br') {
      _gap = false;
      _broken = false;
      _write('\n', here.inline, link);
    } else if (image) {
      final href =
          node.attributes['src'] ??
          node.attributes['href'] ??
          node.attributes.entries
              .where((x) => x.key.toString().endsWith(':href'))
              .firstOrNull
              ?.value;
      final pathToImage = href == null ? null : _resolve(path, href)?.$1;
      if (pathToImage != null) {
        // A linked image is targetable just like ordinary anchored artwork.
        if (link != null) _links.add(_Slice(0, 1, link));
        _flush(media: pathToImage);
      } else {
        _inline(node.attributes['alt'] ?? '', here, link);
      }
    } else {
      for (final child in node.nodes) {
        _visit(child, here, link, depth + 1);
      }
      if ((tag == 'td' || tag == 'th') && _buffer.isNotEmpty) {
        _gap = true;
        _gapMark = _unmarked;
        _gapLink = null;
      }
    }

    if (split) {
      _flush();
      _role = outer.$1;
      _level = outer.$2;
      _style = outer.$3;
    }
  }
}
