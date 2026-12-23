part of '../engine.dart';

typedef _Location = (String, String);
typedef _Style = ({
  bool bold,
  bool italic,
  bool underline,
  bool code,
  bool subscript,
  bool superscript,
  String? ruby,
});

const _unmarked = (
  bold: false,
  italic: false,
  underline: false,
  code: false,
  subscript: false,
  superscript: false,
  ruby: null,
);

const _discarded = {
  'head',
  'script',
  'style',
  'iframe',
  'object',
  'embed',
  'template',
  'canvas',
  'noscript',
};
const _structure = {
  'address',
  'article',
  'aside',
  'blockquote',
  'caption',
  'dd',
  'div',
  'dl',
  'dt',
  'figcaption',
  'figure',
  'footer',
  'header',
  'hgroup',
  'hr',
  'li',
  'main',
  'nav',
  'ol',
  'p',
  'pre',
  'section',
  'table',
  'tbody',
  'tfoot',
  'thead',
  'tr',
  'ul',
};
const _dense = {'h1', 'h2', 'h3', 'h4', 'h5', 'h6'};
const _flowWhite = {
  'normal',
  'nowrap',
  'pre',
  'pre-line',
  'pre-wrap',
  'break-spaces',
};
final _spaces = RegExp(r'[ \t\r\n\f]+');
final _line = RegExp(r'[\r\n]');
final _cjk = RegExp(r'[㐀-鿿豈-﫿ぁ-ヿ]');
final _nonTextSpace = RegExp(r'^[ \r\n\t\f]*$');

_Location? _resolve(String path, String href) {
  if (href.trim().isEmpty) return null;
  try {
    final link = Uri.parse(href.trim());
    if (link.hasScheme || link.hasAuthority) return null;
    final dir = link.path.isEmpty && !link.hasQuery
        ? Uri(path: '/$path').replace(fragment: link.fragment)
        : Uri(path: '/$path').resolveUri(link);
    // Uri.path and Uri.fragment retain encoded octets. Decode only once.
    final name = Uri.decodeComponent(dir.path).substring(1);
    final fragment = Uri.decodeComponent(dir.fragment);
    if (name.isEmpty ||
        name.contains('\\') ||
        name.contains('\u0000') ||
        name.split('/').any((s) => s == '..'))
      return null;
    return (name, fragment);
  } on FormatException {
    return null;
  }
}

final _bracketedNote = RegExp(
  r'^(?:\[\s*[0-9０-９]{1,5}\s*\]|［\s*[0-9０-９]{1,5}\s*］|〔\s*[0-9０-９]{1,5}\s*〕|【\s*[0-9０-９]{1,5}\s*】)$',
);
final _noteNumber = RegExp(r'^[0-9０-９]{1,5}$');
final _noteId = RegExp(
  r'^(?:[_-]*(?:fn|ftn|edn|footnote|endnote|rearnote|note))[_.:-]*[0-9]{1,6}(?:[_.:-][0-9]+)*$',
  caseSensitive: false,
);
final _knownBackId = RegExp(
  r'^[_-]*(?:ref|fnref|ftnref|ednref|footnoteref|endnoteref|noteref|backref)[_.:-]*[0-9]+',
  caseSensitive: false,
);

bool _looksLikeNote(String path, String href, html.Element link) {
  final target = _resolve(path, href);
  if (target == null || target.$2.isEmpty || _knownBackId.hasMatch(target.$2))
    return false;
  final label = link.text.trim();
  return _bracketedNote.hasMatch(label) ||
      (_noteNumber.hasMatch(label) && _noteId.hasMatch(target.$2));
}

class _EpubFiles {
  _EpubFiles.memory(this.memory) : folder = '', entries = const {};
  _EpubFiles.disk(this.folder, this.entries) : memory = const {};
  final String folder;
  final Map<String, int> entries;
  final Map<String, Uint8List> memory;

  bool containsKey(String path) =>
      entries.containsKey(path) || memory.containsKey(path);

  int? size(String path) {
    final index = entries[path];
    return index == null
        ? memory[path]?.length
        : File('$folder/$index').lengthSync();
  }

  Uint8List? read(String path) {
    final index = entries[path];
    if (index == null) return memory[path];
    final file = File('$folder/$index');
    if (file.lengthSync() > 24 * 1024 * 1024) {
      throw FormatException('单个正文资源超过 24 MiB：$path');
    }
    return file.readAsBytesSync();
  }
}

