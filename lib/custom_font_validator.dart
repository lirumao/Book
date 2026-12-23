import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

const int maxCustomFontBytes = 48 * 1024 * 1024;
const int _sfntTrueType = 0x00010000;
const int _sfntAppleTrue = 0x74727565; // 'true'
const int _sfntOpenType = 0x4F54544F; // 'OTTO'
const int _tagTtcf = 0x74746366; // 'ttcf'
const int _tagWoff = 0x774F4646; // 'wOFF'
const int _tagWoff2 = 0x774F4632; // 'wOF2'
const int _headMagic = 0x5F0F3CF5;

class FontValidationException implements Exception {
  const FontValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

class ParsedFontInfo {
  const ParsedFontInfo({
    required this.extension,
    required this.numGlyphs,
    this.familyName,
    this.fullName,
  });

  final String extension;
  final int numGlyphs;
  final String? familyName;
  final String? fullName;
}

class ImportedCustomFontFile {
  const ImportedCustomFontFile({
    required this.id,
    required this.fileName,
    required this.displayName,
    required this.extension,
    required this.sizeBytes,
    required this.alreadyExisted,
    required this.bytes,
  });

  final String id;
  final String fileName;
  final String displayName;
  final String extension;
  final int sizeBytes;
  final bool alreadyExisted;
  final Uint8List bytes;
}

/// Validates SFNT (.ttf / .otf) binary structure and extracts display metadata.
ParsedFontInfo validateFontBytes(Uint8List bytes) {
  if (bytes.isEmpty) {
    throw const FontValidationException('字体文件为空');
  }
  if (bytes.length > maxCustomFontBytes) {
    throw const FontValidationException('字体文件超过 48 MB 容量限制');
  }
  if (bytes.length < 12) {
    throw const FontValidationException(
      '不是有效的 TrueType (.ttf) 或 OpenType (.otf) 字体文件',
    );
  }
  final data = ByteData.sublistView(bytes);
  final sfntVersion = data.getUint32(0, Endian.big);
  final String extension;
  if (sfntVersion == _sfntTrueType || sfntVersion == _sfntAppleTrue) {
    extension = 'ttf';
  } else if (sfntVersion == _sfntOpenType) {
    extension = 'otf';
  } else if (sfntVersion == _tagTtcf) {
    throw const FontValidationException(
      '暂不支持字体集合 (.ttc)，请选择单个 .ttf 或 .otf 字体文件',
    );
  } else if (sfntVersion == _tagWoff || sfntVersion == _tagWoff2) {
    throw const FontValidationException(
      '暂不支持网页字体 (.woff/.woff2)，请选择 .ttf 或 .otf 文件',
    );
  } else {
    throw const FontValidationException(
      '不是有效的 TrueType (.ttf) 或 OpenType (.otf) 字体文件',
    );
  }

  final numTables = data.getUint16(4, Endian.big);
  if (numTables < 1 || numTables > 256) {
    throw const FontValidationException('字体表目录无效或文件已损坏');
  }
  final dirEnd = 12 + numTables * 16;
  if (dirEnd > bytes.length) {
    throw const FontValidationException('字体文件不完整或已截断');
  }

  final tables = <String, ({int offset, int length})>{};
  for (var i = 0; i < numTables; i++) {
    final recordOffset = 12 + i * 16;
    final tag = String.fromCharCodes(
      bytes.sublist(recordOffset, recordOffset + 4),
    );
    final offset = data.getUint32(recordOffset + 8, Endian.big);
    final length = data.getUint32(recordOffset + 12, Endian.big);
    if (offset < dirEnd || length == 0 || offset + length > bytes.length) {
      throw const FontValidationException('字体数据表越界或文件已损坏');
    }
    if (tables.containsKey(tag)) {
      throw const FontValidationException('字体包含重复的数据表，文件已损坏');
    }
    tables[tag] = (offset: offset, length: length);
  }

  const requiredTables = ['head', 'hhea', 'maxp', 'hmtx', 'cmap', 'name'];
  for (final req in requiredTables) {
    if (!tables.containsKey(req)) {
      throw FontValidationException('字体缺少必要数据表（$req），无法使用');
    }
  }
  if (extension == 'ttf') {
    if (!tables.containsKey('glyf') || !tables.containsKey('loca')) {
      throw const FontValidationException('TrueType 字体缺少轮廓数据表，无法使用');
    }
  } else {
    if (!tables.containsKey('CFF ') && !tables.containsKey('CFF2')) {
      throw const FontValidationException('OpenType 字体缺少轮廓数据表，无法使用');
    }
  }

  final head = tables['head']!;
  if (head.length < 54) {
    throw const FontValidationException('字体 head 表损坏');
  }
  if (data.getUint32(head.offset + 12, Endian.big) != _headMagic) {
    throw const FontValidationException('字体头校验失败，文件已损坏');
  }
  final unitsPerEm = data.getUint16(head.offset + 18, Endian.big);
  if (unitsPerEm < 16 || unitsPerEm > 16384) {
    throw const FontValidationException('字体度量参数无效，文件已损坏');
  }

  final maxp = tables['maxp']!;
  if (maxp.length < 6) {
    throw const FontValidationException('字体 maxp 表损坏');
  }
  final numGlyphs = data.getUint16(maxp.offset + 4, Endian.big);
  if (numGlyphs <= 0) {
    throw const FontValidationException('字体不包含任何可用字形');
  }

  final cmap = tables['cmap']!;
  if (cmap.length < 12) {
    throw const FontValidationException('字体字符映射表（cmap）损坏');
  }
  final numSubtables = data.getUint16(cmap.offset + 2, Endian.big);
  final subtableHeaderEnd = 4 + numSubtables * 8;
  if (numSubtables <= 0 || subtableHeaderEnd > cmap.length) {
    throw const FontValidationException('字体字符映射表（cmap）损坏');
  }
  var hasValidSubtable = false;
  for (var i = 0; i < numSubtables; i++) {
    final subOffset = data.getUint32(cmap.offset + 4 + i * 8 + 4, Endian.big);
    if (subOffset >= subtableHeaderEnd && subOffset + 4 <= cmap.length) {
      hasValidSubtable = true;
      break;
    }
  }
  if (!hasValidSubtable) {
    throw const FontValidationException('字体缺少有效的字符映射子表');
  }

  final names = _extractFontNames(bytes, data, tables['name']!);
  return ParsedFontInfo(
    extension: extension,
    numGlyphs: numGlyphs,
    familyName: names.familyName,
    fullName: names.fullName,
  );
}

({String? familyName, String? fullName}) _extractFontNames(
  Uint8List bytes,
  ByteData data,
  ({int offset, int length}) table,
) {
  if (table.length < 6) return (familyName: null, fullName: null);
  final count = data.getUint16(table.offset + 2, Endian.big);
  final stringOffset = data.getUint16(table.offset + 4, Endian.big);
  if (6 + count * 12 > table.length || stringOffset > table.length) {
    return (familyName: null, fullName: null);
  }
  String? bestFamily;
  int bestFamilyScore = -1;
  String? bestFull;
  int bestFullScore = -1;

  for (var i = 0; i < count; i++) {
    final rec = table.offset + 6 + i * 12;
    final platformId = data.getUint16(rec, Endian.big);
    final encodingId = data.getUint16(rec + 2, Endian.big);
    final languageId = data.getUint16(rec + 4, Endian.big);
    final nameId = data.getUint16(rec + 6, Endian.big);
    if (nameId != 1 && nameId != 4) continue;
    final strLen = data.getUint16(rec + 8, Endian.big);
    final strOff = data.getUint16(rec + 10, Endian.big);
    final absStart = table.offset + stringOffset + strOff;
    final absEnd = absStart + strLen;
    if (strLen == 0 || absEnd > table.offset + table.length) continue;

    String? decoded;
    int score = -1;
    if (platformId == 3 && (encodingId == 1 || encodingId == 10)) {
      decoded = _decodeUtf16Be(bytes, absStart, strLen);
      score = switch (languageId) {
        0x0804 => 100, // zh-CN
        0x1004 => 90, // zh-SG
        0x0404 || 0x0C04 => 80, // zh-TW / zh-HK
        0x0409 => 60, // en-US
        _ => 40,
      };
    } else if (platformId == 0) {
      decoded = _decodeUtf16Be(bytes, absStart, strLen);
      score = 50;
    } else if (platformId == 1 && encodingId == 0) {
      decoded = latin1.decode(bytes.sublist(absStart, absEnd), allowInvalid: true);
      score = languageId == 0 ? 30 : 20;
    }
    if (decoded == null) continue;
    final cleaned = sanitizeFontDisplayName(decoded);
    if (cleaned.isEmpty) continue;
    if (nameId == 1 && score > bestFamilyScore) {
      bestFamilyScore = score;
      bestFamily = cleaned;
    } else if (nameId == 4 && score > bestFullScore) {
      bestFullScore = score;
      bestFull = cleaned;
    }
  }
  return (familyName: bestFamily, fullName: bestFull);
}

String? _decodeUtf16Be(Uint8List bytes, int start, int length) {
  if (length < 2 || length.isOdd) return null;
  final codeUnits = List<int>.generate(
    length ~/ 2,
    (i) => (bytes[start + i * 2] << 8) | bytes[start + i * 2 + 1],
    growable: false,
  );
  return String.fromCharCodes(codeUnits);
}

String sanitizeFontDisplayName(String raw) {
  final stripped = raw
      .replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (stripped.length <= 64) return stripped;
  return stripped.substring(0, 64).trim();
}

String fallbackFontNameFromFileName(String originalName) {
  final base = originalName.split(RegExp(r'[/\\]')).last;
  final withoutExt = base.replaceFirst(
    RegExp(r'\.(ttf|otf)$', caseSensitive: false),
    '',
  );
  final cleaned = sanitizeFontDisplayName(withoutExt);
  return cleaned.isEmpty ? '自定义字体' : cleaned;
}

/// Validates and copies a font file into the app's private fonts directory
/// on a background isolate so UI stays responsive.
Future<ImportedCustomFontFile> importCustomFontFileInBackground({
  required String sourcePath,
  required String fontsDirPath,
  required String originalDisplayName,
  bool deleteSourceAfterImport = false,
}) {
  return Isolate.run(
    () => _importCustomFontFileSync(
      sourcePath: sourcePath,
      fontsDirPath: fontsDirPath,
      originalDisplayName: originalDisplayName,
      deleteSourceAfterImport: deleteSourceAfterImport,
    ),
    debugName: 'leaf-custom-font-import',
  );
}

ImportedCustomFontFile _importCustomFontFileSync({
  required String sourcePath,
  required String fontsDirPath,
  required String originalDisplayName,
  required bool deleteSourceAfterImport,
}) {
  final source = File(sourcePath);
  File? tempTarget;
  try {
    final stat = source.statSync();
    if (stat.type != FileSystemEntityType.file) {
      throw const FontValidationException('所选字体文件不存在或无法读取');
    }
    if (stat.size <= 0) {
      throw const FontValidationException('字体文件为空');
    }
    if (stat.size > maxCustomFontBytes) {
      throw const FontValidationException('字体文件超过 48 MB 容量限制');
    }
    final bytes = source.readAsBytesSync();
    final info = validateFontBytes(bytes);
    final id = sha256.convert(bytes).toString();
    final fileName = '$id.${info.extension}';
    final dir = Directory(fontsDirPath);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final destination = File('${dir.path}${Platform.pathSeparator}$fileName');
    final alreadyExisted = destination.existsSync();
    if (!alreadyExisted) {
      tempTarget = File(
        '${destination.path}.new-$pid-${DateTime.now().microsecondsSinceEpoch}',
      );
      tempTarget.writeAsBytesSync(bytes, flush: true);
      tempTarget.renameSync(destination.path);
      tempTarget = null;
    }
    final displayName = info.fullName?.isNotEmpty == true
        ? info.fullName!
        : (info.familyName?.isNotEmpty == true
              ? info.familyName!
              : fallbackFontNameFromFileName(originalDisplayName));
    return ImportedCustomFontFile(
      id: id,
      fileName: fileName,
      displayName: displayName,
      extension: info.extension,
      sizeBytes: bytes.length,
      alreadyExisted: alreadyExisted,
      bytes: bytes,
    );
  } finally {
    if (tempTarget != null && tempTarget.existsSync()) {
      try {
        tempTarget.deleteSync();
      } on FileSystemException {}
    }
    if (deleteSourceAfterImport) {
      try {
        if (source.existsSync()) source.deleteSync();
      } on FileSystemException {}
    }
  }
}
