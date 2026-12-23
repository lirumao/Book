part of 'main.dart';

const defaultAppFontId = 'noto-sans-sc';
const defaultAppFontFamily = 'LeafNotoSansSC';
const defaultAppFontLabel = '思源黑体';
const simplifiedReaderFont = defaultAppFontFamily;
const customFontPrefix = 'custom:';
const customFontsSettingsKey = 'customFonts';
const customFontsDirName = 'custom-fonts';

final _safeCustomFontId = RegExp(r'^[a-f0-9]{64}$');
final _safeCustomFontFile = RegExp(r'^[a-f0-9]{64}\.(ttf|otf)$');

typedef CustomFontRegister =
    Future<void> Function(String family, Uint8List bytes);

Future<void> _defaultRegisterFontBytes(String family, Uint8List bytes) async {
  final loader = FontLoader(family)
    ..addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
  await loader.load();
}

class CustomFontEntry {
  const CustomFontEntry({
    required this.id,
    required this.name,
    required this.file,
    required this.extension,
    required this.sizeBytes,
    required this.addedAt,
  });

  final String id;
  final String name;
  final String file;
  final String extension;
  final int sizeBytes;
  final int addedAt;

  String get fontId => '$customFontPrefix$id';
  String get family => customFontFamilyName(id);

  RowData toRow() => {
    'id': id,
    'name': name,
    'file': file,
    'ext': extension,
    'size': sizeBytes,
    'addedAt': addedAt,
  };

  static CustomFontEntry? fromRow(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final name = raw['name'];
    final file = raw['file'];
    final ext = raw['ext'];
    final size = raw['size'];
    final addedAt = raw['addedAt'];
    if (id is! String || !_safeCustomFontId.hasMatch(id)) return null;
    if (file is! String ||
        !_safeCustomFontFile.hasMatch(file) ||
        !file.startsWith('$id.')) {
      return null;
    }
    final resolvedExt = ext is String && (ext == 'ttf' || ext == 'otf')
        ? ext
        : file.substring(file.length - 3);
    final resolvedName = name is String && name.trim().isNotEmpty
        ? sanitizeFontDisplayName(name)
        : '自定义字体';
    return CustomFontEntry(
      id: id,
      name: resolvedName,
      file: file,
      extension: resolvedExt,
      sizeBytes: size is int && size > 0 ? size : 0,
      addedAt: addedAt is int ? addedAt : 0,
    );
  }
}

String customFontFamilyName(String id) {
  final prefix = id.length >= 16 ? id.substring(0, 16) : id;
  return 'LeafCustomFont_$prefix';
}

List<CustomFontEntry> customFontEntries(RowData style) {
  final raw = style[customFontsSettingsKey];
  if (raw is! List) return const [];
  final entries = <CustomFontEntry>[];
  final seen = <String>{};
  for (final item in raw) {
    final entry = CustomFontEntry.fromRow(item);
    if (entry != null && seen.add(entry.id)) {
      entries.add(entry);
    }
  }
  return entries;
}

CustomFontEntry? findCustomFont(RowData style, String id) {
  for (final entry in customFontEntries(style)) {
    if (entry.id == id) return entry;
  }
  return null;
}

String activeFontId(RowData style) {
  final raw = style['font'];
  if (raw == defaultAppFontId || raw == 'pingfang-sc') {
    return defaultAppFontId;
  }
  if (raw == 'sans' || raw == 'serif') return raw as String;
  if (raw is String && raw.startsWith(customFontPrefix)) {
    final id = raw.substring(customFontPrefix.length);
    if (findCustomFont(style, id) != null) return raw;
    return defaultAppFontId;
  }
  if (raw == null && style['sans'] == true) return 'sans';
  return defaultAppFontId;
}

String readerFamily(RowData style) {
  final id = activeFontId(style);
  return switch (id) {
    defaultAppFontId => defaultAppFontFamily,
    'sans' => 'sans-serif',
    'serif' => 'serif',
    _ when id.startsWith(customFontPrefix) => customFontFamilyName(
      id.substring(customFontPrefix.length),
    ),
    _ => defaultAppFontFamily,
  };
}

List<String> readerFontFallback(RowData style) {
  final family = readerFamily(style);
  if (family == defaultAppFontFamily) {
    return const ['sans-serif'];
  }
  return const [defaultAppFontFamily, 'sans-serif'];
}

String appFontFamily(RowData style) => readerFamily(style);
List<String> appFontFallback(RowData style) => readerFontFallback(style);

String readerFontLabel(RowData style) {
  final id = activeFontId(style);
  return switch (id) {
    defaultAppFontId => defaultAppFontLabel,
    'sans' => '系统黑体',
    'serif' => '系统宋体',
    _ when id.startsWith(customFontPrefix) =>
      findCustomFont(style, id.substring(customFontPrefix.length))?.name ??
          defaultAppFontLabel,
    _ => defaultAppFontLabel,
  };
}

class CustomFontStore {
  CustomFontStore({CustomFontRegister? registerFont})
    : _registerFont = registerFont ?? _defaultRegisterFontBytes;

  CustomFontRegister _registerFont;
  final Set<String> _registeredIds = <String>{};
  final Map<String, Future<bool>> _loading = <String, Future<bool>>{};

  @visibleForTesting
  void setRegisterForTesting(CustomFontRegister? registerFont) {
    _registerFont = registerFont ?? _defaultRegisterFontBytes;
  }

  @visibleForTesting
  void resetForTesting() {
    _registeredIds.clear();
    _loading.clear();
  }

  bool isRegistered(String id) => _registeredIds.contains(id);

  Directory get fontsDirectory =>
      Directory('$root${Platform.pathSeparator}$customFontsDirName');

  File fileFor(CustomFontEntry entry) =>
      File('${fontsDirectory.path}${Platform.pathSeparator}${entry.file}');

  void _writeEntries(List<CustomFontEntry> entries) {
    if (entries.isEmpty) {
      settings.remove(customFontsSettingsKey);
    } else {
      settings[customFontsSettingsKey] = [
        for (final entry in entries) entry.toRow(),
      ];
    }
  }

  Future<void> restoreOnStartup() async {
    _cleanupStaleTempFiles();
    final entries = customFontEntries(settings);
    var changed = false;
    final validEntries = <CustomFontEntry>[];
    for (final entry in entries) {
      final file = fileFor(entry);
      if (await file.exists()) {
        validEntries.add(entry);
      } else {
        changed = true;
      }
    }
    if (changed) {
      _writeEntries(validEntries);
    }
    if (settings['font'] == 'pingfang-sc') {
      settings['font'] = defaultAppFontId;
      changed = true;
    }

    final rawSelected = settings['font'];
    if (rawSelected is String && rawSelected.startsWith(customFontPrefix)) {
      final id = rawSelected.substring(customFontPrefix.length);
      final activeEntry = validEntries.where((e) => e.id == id).firstOrNull;
      if (activeEntry == null) {
        settings['font'] = defaultAppFontId;
        changed = true;
      } else {
        final ok = await ensureRegistered(activeEntry);
        if (!ok) {
          settings['font'] = defaultAppFontId;
          changed = true;
        }
      }
    }
    if (changed) {
      persist();
    }
  }

  Future<void> syncAfterStateRestore() async {
    await restoreOnStartup();
    _appearanceRevision.value++;
  }

  void _cleanupStaleTempFiles() {
    try {
      final dir = fontsDirectory;
      if (!dir.existsSync()) return;
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is File && entity.path.contains('.new-')) {
          try {
            entity.deleteSync();
          } on FileSystemException {}
        }
      }
    } on FileSystemException {}
  }

  Future<bool> ensureRegistered(CustomFontEntry entry) {
    if (_registeredIds.contains(entry.id)) return Future<bool>.value(true);
    final inflight = _loading[entry.id];
    if (inflight != null) return inflight;
    final future = _loadAndRegister(entry);
    _loading[entry.id] = future;
    future.whenComplete(() => _loading.remove(entry.id));
    return future;
  }

  Future<void> ensureAllRegistered() async {
    final entries = customFontEntries(settings);
    for (final entry in entries) {
      await ensureRegistered(entry);
    }
  }

  Future<bool> _loadAndRegister(CustomFontEntry entry) async {
    try {
      final file = fileFor(entry);
      if (!await file.exists()) return false;
      final bytes = await file.readAsBytes();
      await Isolate.run(() => validateFontBytes(bytes));
      await _registerFont(entry.family, bytes);
      _registeredIds.add(entry.id);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<CustomFontEntry?> pickAndImport({bool selectAfterImport = true}) async {
    final picked = await bridge.invokeListMethod<dynamic>('pickFont');
    if (picked == null || picked.length < 2) return null;
    final displayName = picked[0] is String ? picked[0] as String : '自定义字体';
    final stagedPath = picked[1];
    if (stagedPath is! String || stagedPath.isEmpty) {
      throw const FontValidationException('无法读取所选字体文件');
    }
    return importFromFile(
      sourcePath: stagedPath,
      originalDisplayName: displayName,
      deleteSourceAfterImport: true,
      selectAfterImport: selectAfterImport,
    );
  }

  Future<CustomFontEntry> importFromFile({
    required String sourcePath,
    String? originalDisplayName,
    bool deleteSourceAfterImport = false,
    bool selectAfterImport = true,
  }) async {
    final dirPath = fontsDirectory.path;
    final imported = await importCustomFontFileInBackground(
      sourcePath: sourcePath,
      fontsDirPath: dirPath,
      originalDisplayName:
          originalDisplayName ?? sourcePath.split(RegExp(r'[/\\]')).last,
      deleteSourceAfterImport: deleteSourceAfterImport,
    );
    final targetFile = File(
      '$dirPath${Platform.pathSeparator}${imported.fileName}',
    );
    final entry = CustomFontEntry(
      id: imported.id,
      name: imported.displayName,
      file: imported.fileName,
      extension: imported.extension,
      sizeBytes: imported.sizeBytes,
      addedAt: DateTime.now().millisecondsSinceEpoch,
    );
    try {
      await _registerFont(entry.family, imported.bytes);
      _registeredIds.add(entry.id);
    } catch (_) {
      if (!imported.alreadyExisted) {
        try {
          if (await targetFile.exists()) await targetFile.delete();
        } on FileSystemException {}
      }
      throw const FontValidationException('字体文件损坏或引擎无法加载');
    }

    final previousFonts = settings[customFontsSettingsKey];
    final previousFontSelection = settings['font'];
    final previousHadFont = settings.containsKey('font');
    final previousHadSans = settings.containsKey('sans');
    final previousSans = settings['sans'];

    final entries = customFontEntries(settings);
    final existingIndex = entries.indexWhere((e) => e.id == entry.id);
    final updated = List<CustomFontEntry>.of(entries);
    if (existingIndex >= 0) {
      updated[existingIndex] = entry;
    } else {
      updated.insert(0, entry);
    }
    _writeEntries(updated);
    if (selectAfterImport) {
      settings['font'] = entry.fontId;
      settings.remove('sans');
    }

    if (!persist()) {
      if (previousFonts == null) {
        settings.remove(customFontsSettingsKey);
      } else {
        settings[customFontsSettingsKey] = previousFonts;
      }
      if (previousHadFont) {
        settings['font'] = previousFontSelection;
      } else {
        settings.remove('font');
      }
      if (previousHadSans) {
        settings['sans'] = previousSans;
      } else {
        settings.remove('sans');
      }
      if (!imported.alreadyExisted) {
        try {
          if (await targetFile.exists()) await targetFile.delete();
        } on FileSystemException {}
        _registeredIds.remove(entry.id);
      }
      throw const FontValidationException('无法保存字体设置，请检查可用存储空间');
    }
    _appearanceRevision.value++;
    return entry;
  }

  Future<bool> selectFont(String fontId) async {
    String normalized = fontId;
    if (fontId.startsWith(customFontPrefix)) {
      final id = fontId.substring(customFontPrefix.length);
      final entry = findCustomFont(settings, id);
      if (entry == null) return false;
      final ok = await ensureRegistered(entry);
      if (!ok) return false;
    } else if (fontId != defaultAppFontId &&
        fontId != 'sans' &&
        fontId != 'serif') {
      normalized = defaultAppFontId;
    }

    final previousHadFont = settings.containsKey('font');
    final previousFont = settings['font'];
    final previousHadSans = settings.containsKey('sans');
    final previousSans = settings['sans'];

    settings['font'] = normalized;
    settings.remove('sans');
    if (!persist()) {
      if (previousHadFont) {
        settings['font'] = previousFont;
      } else {
        settings.remove('font');
      }
      if (previousHadSans) {
        settings['sans'] = previousSans;
      } else {
        settings.remove('sans');
      }
      return false;
    }
    _appearanceRevision.value++;
    return true;
  }

  Future<bool> deleteCustomFont(String id) async {
    final entries = customFontEntries(settings);
    final index = entries.indexWhere((e) => e.id == id);
    if (index < 0) return false;
    final removed = entries[index];
    final wasActive = activeFontId(settings) == removed.fontId;

    final previousFonts = settings[customFontsSettingsKey];
    final previousHadFont = settings.containsKey('font');
    final previousFont = settings['font'];

    final updated = List<CustomFontEntry>.of(entries)..removeAt(index);
    _writeEntries(updated);
    if (wasActive) {
      settings['font'] = defaultAppFontId;
    }

    if (!persist()) {
      if (previousFonts == null) {
        settings.remove(customFontsSettingsKey);
      } else {
        settings[customFontsSettingsKey] = previousFonts;
      }
      if (previousHadFont) {
        settings['font'] = previousFont;
      } else {
        settings.remove('font');
      }
      return false;
    }

    _registeredIds.remove(removed.id);
    _appearanceRevision.value++;

    final file = fileFor(removed);
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {}
    return true;
  }
}

final customFontStore = CustomFontStore();
