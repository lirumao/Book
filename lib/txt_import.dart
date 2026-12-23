part of 'main.dart';

const txtEncodings = [
  'utf-8',
  'utf-16le',
  'utf-16be',
  'gb18030',
  'gbk',
  'big5',
];
const _txtLimit = 5000000;
const _txtNames = {
  'utf-8': 'UTF-8',
  'utf-16le': 'UTF-16 LE',
  'utf-16be': 'UTF-16 BE',
  'gb18030': 'GB18030',
  'gbk': 'GBK',
  'big5': 'Big5（繁体中文）',
};
typedef _DecodedTxt = ({
  String text,
  String encoding,
  List<String> alternatives,
});

Future<_DecodedTxt> _decodeTxt(
  Uint8List data, {
  String? requested,
  bool preserveLegacy = false,
}) async {
  if (data.isEmpty) throw const FormatException('TXT 文件为空');
  if (data.lengthInBytes > _txtLimit) {
    throw const FormatException('目前 TXT 文件上限为 5 MB');
  }
  final hasNul = data.contains(0);
  if (preserveLegacy ||
      (!hasNul && (requested == null || requested == 'utf-8'))) {
    try {
      return (
        text: utf8.decode(data),
        encoding: 'utf-8',
        alternatives: const <String>[],
      );
    } on FormatException {
      if (preserveLegacy) {
        // Do not reinterpret an old book; its progress and highlights are
        // offsets into exactly the text read by the previous release.
        final text = await bridge.invokeMethod<String>('gb', data);
        if (text == null) throw const FormatException('无法读取旧 TXT 的编码');
        return (
          text: text,
          encoding: 'gb18030',
          alternatives: const <String>[],
        );
      }
      if (requested == 'utf-8') rethrow;
    }
  }
  final decoded = await bridge.invokeMapMethod<String, dynamic>('txtDecode', {
    'bytes': data,
    if (requested != null) 'encoding': requested,
  });
  final text = decoded?['text'];
  final encoding = decoded?['encoding'];
  if (text is! String ||
      encoding is! String ||
      !txtEncodings.contains(encoding)) {
    throw const FormatException('无法读取 TXT 编码');
  }
  final alternatives = <String>[
    for (final value in (decoded?['alternatives'] as List?) ?? const [])
      if (value is String && value != encoding && txtEncodings.contains(value))
        value,
  ];
  return (text: text, encoding: encoding, alternatives: alternatives);
}

Book _openUtf8TxtWorker((String, String) args) {
  final file = File(args.$2);
  if (file.lengthSync() > _txtLimit) {
    throw const FormatException('目前 TXT 文件上限为 5 MB');
  }
  final bytes = file.readAsBytesSync();
  if (bytes.isEmpty || bytes.contains(0)) {
    throw const FormatException('TXT 文件不可读，请检查编码');
  }
  return plain(args.$1, utf8.decode(bytes));
}

Future<Book> _parseTxt(String title, String text) =>
    compute((a) => plain(a.$1, a.$2), (title, text));

Future<({Book book, String encoding})?> _importTxt(
  BuildContext context,
  String title,
  Uint8List data,
) async {
  late _DecodedTxt decoded;
  try {
    decoded = await _decodeTxt(data);
  } on PlatformException {
    if (!context.mounted) return null;
    final selected = await choices(
      context,
      txtEncodings.map((v) => _txtNames[v]!).toList(growable: false),
      title: '无法自动识别 TXT 编码，请选择原文件的编码',
    );
    if (selected == null) return null;
    decoded = await _decodeTxt(data, requested: txtEncodings[selected]);
  }
  var result = decoded;
  if (result.alternatives.isNotEmpty ||
      const ['gb18030', 'gbk', 'big5'].contains(result.encoding)) {
    if (!context.mounted) return null;
    final codes = [result.encoding, ...result.alternatives];
    final selected = await choices(context, [
      '沿用自动判定：${_txtNames[result.encoding]}',
      for (final code in codes.skip(1)) _txtNames[code]!,
      '选择其他编码',
    ], title: '这份 TXT 可能有多种编码');
    if (selected == null) return null;
    if (selected == codes.length) {
      if (!context.mounted) return null;
      final custom = await choices(
        context,
        txtEncodings.map((v) => _txtNames[v]!).toList(growable: false),
        title: 'TXT 文件编码',
      );
      if (custom == null) return null;
      result = await _decodeTxt(data, requested: txtEncodings[custom]);
    } else if (selected != 0) {
      result = await _decodeTxt(data, requested: codes[selected]);
    }
  }
  return (book: await _parseTxt(title, result.text), encoding: result.encoding);
}

// The large-text route never sends a whole byte array through the platform
// channel. The final normalized Book still fits the legacy locator model.
const largeTxtMaxBytes = 16 * 1024 * 1024;
const _largeTxtUnits = 8000000, _largeTxtLines = 200000, _largeLineUnits = 8192;

Future<Book> openLargeUtf8TxtWorker((String, String) args) async {
  final file = File(args.$2);
  final declared = await file.length();
  if (declared < 1 || declared > largeTxtMaxBytes) {
    throw const FormatException('大 TXT 须为 16 MiB 以内的 UTF-8 文件');
  }
  var bytes = 0, units = 0, pendingLine = 0, physicalLines = 0;
  Stream<List<int>> boundedBytes() async* {
    await for (final chunk in file.openRead()) {
      bytes += chunk.length;
      if (bytes > largeTxtMaxBytes)
        throw const FormatException('TXT 超过 16 MiB');
      yield chunk;
    }
  }

  Stream<String> boundedText() async* {
    await for (final chunk in const Utf8Decoder().bind(boundedBytes())) {
      units += chunk.length;
      if (units > _largeTxtUnits) throw const FormatException('TXT 正文过长，请分卷');
      for (final unit in chunk.codeUnits) {
        if (unit == 0)
          throw const FormatException('超过 5 MB 的 TXT 须使用 UTF-8 编码');
        if (unit == 10 || unit == 13) {
          pendingLine = 0;
        } else if (++pendingLine > _largeLineUnits) {
          throw const FormatException('TXT 存在超过 8192 字符的单行，请先分段');
        }
      }
      yield chunk;
    }
  }

  final book = Book(args.$1);
  try {
    await for (final line in const LineSplitter().bind(boundedText())) {
      if (++physicalLines > _largeTxtLines)
        throw const FormatException('TXT 行数过多，请分卷');
      addPlainLine(book, line);
    }
  } on FormatException catch (e) {
    if (e.source != null)
      throw const FormatException('超过 5 MB 的 TXT 仅支持 UTF-8，请转换后重试');
    rethrow;
  }
  if (bytes != declared) throw const FormatException('TXT 文件读取过程中有变化，请重试');
  return book.finish();
}
