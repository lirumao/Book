part of '../main.dart';

extension _ShelfBackup on _Shelf {

  Set<String> _referencedBackupFiles(Map bookEntries) => {
    for (final item in bookEntries.entries) ...[
      item.key as String,
      if (_customCoverFile(item.key as String, item.value as RowData)
          case final String path)
        path,
    ],
  };

  Future<void> _restoreReadingBackup(Object? supplied) async {
    String? token;
    try {
      final Uint8List raw;
      final Set<String> files;
      if (supplied is Map && supplied['token'] is String) {
        token = supplied['token'] as String;
        final entries = supplied['files'];
        final metadata = supplied['metadata'];
        if (metadata is! Uint8List ||
            entries is! List ||
            entries.any((value) => value is! String)) {
          throw const FormatException('完整备份清单格式异常');
        }
        files = entries.cast<String>().toSet();
        if (files.length != entries.length) {
          throw const FormatException('完整备份存在重复文件');
        }
        raw = metadata;
      } else if (supplied is Uint8List) {
        files = {};
        raw = supplied;
      } else {
        throw const FormatException('阅读备份格式无效');
      }
      final snapshot = validateArchive(jsonDecode(utf8.decode(raw)));
      final backupBooks = snapshot['books'] as Map;
      if (!_referencedBackupFiles(backupBooks).containsAll(files)) {
        throw const FormatException('备份文件与阅读档案不匹配');
      }
      final missing = backupBooks.keys
          .where(
            (id) => !files.contains(id) && !local(id as String).existsSync(),
          )
          .length;
      final explanation = token == null
          ? '这份旧档案不含图书原文件。当前阅读记录会保留为本地副本。'
          : '当前阅读记录会保留为本地副本。'
                '${missing == 0 ? '' : '仍有 $missing 本书缺少原文件，需要重新导入。'}';
      if (!mounted ||
          await choices(
                context,
                ['恢复备份并替换阅读记录'],
                title: explanation,
                danger: 0,
              ) !=
              0 ||
          !mounted) {
        return;
      }
      await _pauseHistoryMaintenance();
      await flushHistory();
      final stagedHistory = await _stageHistoryGeneration(snapshot);
      // A version-1 rollback pointer plus the previous sealed database is a complete local backup.
      // Book files are immutable and published by the existing preflight/journal.
      atomic(local('before-restore'), utf8.encode(jsonEncode(db)));
      if (token != null) {
        if (await bridge.invokeMethod<bool>('publishLeafBackup', token) !=
            true) {
          throw const FormatException('未能恢复图书文件');
        }
        token = null;
      }
      final old = db;
      db = _compactHistory(snapshot, stagedHistory);
      if (!persist()) {
        db = old;
        throw const FormatException('无法保存恢复结果，原阅读记录已保留');
      }
      historyChanges.value++;
      releaseGlobalReadCaches();
      await customFontStore.syncAfterStateRestore();
      group = '';
      leafSound.applySettings();
      leafSound.warmUp();
      leafHaptics.applySettings();
      leafSound.play(Cue.success);
      leafHaptics.play(LeafHapticIntent.restoreSuccess);
    } finally {
      if (token != null) {
        try {
          await bridge.invokeMethod<void>('discardLeafBackup', token);
        } catch (_) {
          // Stale staging is also pruned natively after a restart.
        }
      }
    }
  }

  Future<void> options() async {
    final i = await choices(context, [
      settings['list'] == true ? '网格视图' : '列表视图',
      '按最近阅读排序',
      '按书名排序',
      '导出完整备份',
      '恢复阅读档案',
      '应用外观',
      '字体管理',
      '交互音效',
      '交互震动',
    ]);
    if (i == null) return;
    if (i == 0) settings['list'] = settings['list'] != true;
    if (i == 1 || i == 2) settings['sort'] = i;
    if (i == 3) {
      try {
        final assets = _referencedBackupFiles(
          books,
        ).where((name) => local(name).existsSync()).toList(growable: false);
        final saved = await bridge.invokeMethod<bool>('saveFullBackup', {
          'name': '$bookAppName-${dateKey(DateTime.now())}.leaf',
          'metadata': await _legacyHistoryMetadata(),
          'files': assets,
        });
        if (saved == true && mounted) {
          leafSound.play(Cue.success);
          leafHaptics.play(LeafHapticIntent.buttonTap);
          await message(context, '备份已保存，包含本机现有的图书和自定义封面');
        }
      } on PlatformException catch (e) {
        leafSound.play(Cue.error);
        leafHaptics.play(LeafHapticIntent.actionFailed);
        if (mounted) {
          await message(
            context,
            e.code == 'HISTORY_V1_LIMIT'
                ? '旧版备份的档案数据最多 32 MB；本次未导出，也未截断阅读记录'
                : '导出失败',
          );
        }
      } catch (_) {
        leafSound.play(Cue.error);
        leafHaptics.play(LeafHapticIntent.actionFailed);
        if (mounted) await message(context, '导出失败');
      }
      return;
    }
    if (i == 4) {
      await open();
      return;
    }
    if (i == 5) {
      if (mounted) await _bookAppearanceOptions(context);
      return;
    }
    if (i == 6) {
      if (mounted) await push(context, const FontManagementPage());
      return;
    }
    if (i == 7) {
      if (mounted) await _soundOptions(context);
      return;
    }
    if (i == 8) {
      if (mounted) await _hapticOptions(context);
      return;
    }
    persist();
    if (mounted) _setState(() {});
  }
}
