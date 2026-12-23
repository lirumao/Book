part of '../main.dart';

extension _ShelfImport on _Shelf {

  void _requestExternal() {
    if (!mounted) return;
    _externalDirty = true;
    if (!busy && !_externalRunning) unawaited(_drainExternal());
  }

  Future<void> _drainExternal() async {
    _externalRunning = true;
    String? direct;
    try {
      while (mounted && _externalDirty && !busy) {
        _externalDirty = false;
        final items = await bridge.invokeListMethod<dynamic>(
          'takeExternalBooks',
        );
        if (!mounted || items == null) return;
        for (final item in items) {
          if (!mounted) return;
          if (item is! Map) continue;
          final error = item['error'];
          final name = item['name'];
          final id = item['id'];
          if (error is String) {
            leafSound.play(Cue.error);
            leafHaptics.play(LeafHapticIntent.actionFailed);
            await message(context, name is String ? '$name：$error' : error);
          } else if (name is String && id is String) {
            await open(null, null, <dynamic>[name, id, false]);
            if (item['open'] == true && books[id] != null) direct = id;
          }
        }
      }
    } on MissingPluginException {
      // Desktop and host tests may not implement the Android inbox.
    } on PlatformException catch (e) {
      if (mounted) await message(context, e.message ?? '无法接收分享的图书');
    } finally {
      _externalRunning = false;
      if (_externalDirty && !busy && mounted) _requestExternal();
    }
    if (mounted &&
        !busy &&
        direct != null &&
        ModalRoute.of(context)?.isCurrent == true) {
      unawaited(open(direct));
    }
  }

  Future<void> open([
    String? key,
    RowData? jumpMark,
    List<dynamic>? incoming,
    bool bookmarkJump = false,
  ]) async {
    if (busy || (_externalRunning && incoming == null)) return;
    final pageContext = context;
    final token = _importSignal.begin(key == null);
    _setState(() => busy = true);
    String? staged;
    try {
      String id;
      if (key == null) {
        final result = incoming ?? await bridge.invokeListMethod('pick');
        if (result == null) return;
        String name = result[0];
        final supplied = result[1];
        final type = name.split('.').last.toLowerCase();
        final raw = supplied is Uint8List ? supplied : null;
        if (type == 'leaf') {
          _importSignal.clear(token);
          await _restoreReadingBackup(supplied);
          return;
        }
        if ((type == 'epub' ||
                type == 'txt' ||
                (incoming != null && type == 'pdf')) &&
            supplied is String &&
            RegExp(r'^[a-f0-9]{64}$').hasMatch(supplied)) {
          id = supplied;
          if (result.length >= 3 && result[2] == true && books[id] == null)
            staged = id;
        } else if (raw != null && raw.isNotEmpty) {
          id = sha256.convert(raw).toString();
        } else {
          throw const FormatException('导入未收到有效的图书文件');
        }
        if (!['epub', 'txt', 'pdf', 'leaf'].contains(type))
          throw const FormatException('请选择 EPUB、TXT、PDF 或 .leaf 阅读档案');
        if (!local(id).existsSync()) {
          if (raw == null) throw const FormatException('图书暂存失败，请重试');
          atomic(local(id), raw);
          staged = id;
        }
        if (books[id] == null) {
          leafSound.play(
            Cue.loading,
            const SoundPlayOptions(emphasis: Emphasis.subtle),
          );
          _importSignal.phase(token, _ImportPhase.reading);
          final title = name.replaceFirst(RegExp(r'\.[^.]+$'), '');
          String? txtEncoding;
          late final Book b;
          var epubIndexPending = false;
          if (type == 'txt') {
            if (!mounted) return;
            if (await local(id).length() > _txtLimit) {
              b = _rememberBook(
                id,
                await compute(openLargeUtf8TxtWorker, (title, local(id).path)),
              );
              txtEncoding = 'utf-8';
            } else {
              final txtBytes = raw ?? await local(id).readAsBytes();
              if (!pageContext.mounted) return;
              final result = await _importTxt(pageContext, title, txtBytes);
              if (result == null) {
                if (staged == id && books[id] == null) {
                  try {
                    await local(id).delete();
                  } on FileSystemException {}
                }
                return;
              }
              b = _rememberBook(id, result.book);
              txtEncoding = result.encoding;
            }
          } else {
            Book? first;
            if (type == 'epub' &&
                await local(id).length() >= _epubHeadMinBytes) {
              _importSignal.phase(token, _ImportPhase.firstChapter);
              first = await _loadEpubHead(id, title);
            }
            if (first == null) {
              _importSignal.phase(token, _ImportPhase.reading);
              b = await loadBook(id, title, type, needCover: true);
            } else {
              b = first;
              epubIndexPending = true;
              if (b.cover == null && b.coverPath != null) {
                try {
                  final cover = await readBookResource(id, b.coverPath!);
                  if (cover != null && cover.lengthInBytes <= 4 * 1024 * 1024)
                    b.cover = cover;
                } on PlatformException {}
              }
            }
          }
          var hasOriginalCover = false;
          if (b.cover != null) {
            try {
              atomic(local('$id.jpg'), b.cover!);
              hasOriginalCover = true;
            } on FileSystemException {
              // A missing cover must not prevent saving a valid book.
            } finally {
              b.cover = null;
            }
          }
          books[id] = <String, dynamic>{
            'title': b.title,
            'author': b.author,
            'type': type,
            'pos': 0,
            'length': b.length,
            if (type == 'epub') 'epubLayout': 2,
            if (epubIndexPending) 'epubIndexPending': true,
            if (txtEncoding != null) 'txtEncoding': txtEncoding,
            'marks': [],
            'coverCatalog': 1,
            'hasOriginalCover': hasOriginalCover,
            'recent': DateTime.now().millisecondsSinceEpoch,
            'group': group,
          };
          if (!persist()) {
            books.remove(id);
            throw const FormatException('保存失败');
          }
          staged = null;
          leafSound.play(Cue.success);
          leafHaptics.play(LeafHapticIntent.importSuccess);
          _importSignal.ready(token);
          return;
        }
        // A duplicate follows the existing open/restore path, not a new import.
        _importSignal.clear(token);
        if (incoming != null) {
          final existing = books[id] as RowData;
          if (existing['hidden'] == true) {
            existing['hidden'] = false;
            if (!persist()) {
              existing['hidden'] = true;
              throw const FormatException('保存失败');
            }
          }
          return;
        }
      } else {
        id = key;
      }
      var m = books[id];
      final sourceStat = await _statLocalBookAsync(id);
      if (sourceStat == null) throw const FormatException('请重新导入原始图书文件');
      final (offerHead, snapshotMissing) = await _canOfferEpubHeadAsync(
        id,
        m,
        jumpMark,
        sourceStat,
      );
      if (!offerHead) {
        final b = await loadBook(
          id,
          m['title'],
          m['type'],
          sourceStat: sourceStat,
          snapshotKnownMissing: snapshotMissing,
        );
        staged = null;
        _recordCanonicalOpen(id, m, b);
        if (mounted)
          await _pushReadingRoute(
            id,
            m,
            jumpMark,
            b,
            bookmarkJump: bookmarkJump,
          );
      } else {
        staged = null;
        if (mounted) await _pushReadingRoute(id, m, null, null);
      }
    } catch (e) {
      leafSound.play(Cue.error);
      leafHaptics.play(LeafHapticIntent.actionFailed);
      _importSignal.clear(token);
      if (staged != null && books[staged] == null) {
        _removeOpenedBook(staged);
        _epubHeads.remove(staged);
        for (final name in [staged, '$staged.jpg']) {
          try {
            if (local(name).existsSync()) local(name).deleteSync();
          } on FileSystemException {
            /* Preserve the original error. */
          }
        }
        _discardBookIndexes(staged);
      }
      if (mounted)
        await message(
          context,
          e is FormatException
              ? e.message
              : e is PlatformException
              ? (e.message ?? '文件错误')
              : '无法读取文件，请检查格式或可用空间。',
        );
    } finally {
      _importSignal.finish(token);
      if (mounted && busy) _setState(() => busy = false);
      if (_externalDirty && !_externalRunning) _requestExternal();
    }
  }

  Future<void> _pushReadingRoute(
    String id,
    RowData m,
    RowData? jumpMark,
    Book? book, {
    bool bookmarkJump = false,
  }) async {
    _setState(() => busy = false);
    final start = jumpMark == null || book == null
        ? null
        : bookmarkJump
        ? ReaderBookmark.resolve(book, id, jumpMark)
        : verifiedAnnotationOffset(book.text, jumpMark);
    if (jumpMark != null && start == null) {
      await message(
        context,
        bookmarkJump ? '这个书签的原文位置无法核实。书签已保留。' : '这个标记的原文位置无法核实。已保留摘录和笔记。',
      );
      return;
    }
    final before = (m['pos'], m['length'], m['done'], m['recent']);
    final route = CupertinoPageRoute<void>(
      builder: (_) => book == null
          ? _EpubColdOpen(id, m)
          : Reader(id, book, startAt: start),
    );
    leafSound.play(Cue.navigate);
    await Navigator.of(context).push(route);
    if (mounted && before != (m['pos'], m['length'], m['done'], m['recent']))
      _setState(() {});
    unawaited(
      route.completed.then((_) {
        trace.Timeline.instantSync('Lanjian.shelf.overlay-removed');
      }),
    );
  }

  Future<void> manage(String id) async {
    var m = books[id];
    final art = local('$id.jpg').existsSync();
    final marks = m['marks'] as List;
    final menu = [
      (_BookAction.archive, '阅读档案'),
      if (m['type'] != 'pdf') (_BookAction.notes, '高亮与批注 · ${marks.length}'),
      (_BookAction.rename, '修改书名'),
      (_BookAction.collection, '移到集合'),
      (_BookAction.finish, m['done'] == null ? '标为已读完' : '开始重读'),
      (_BookAction.cover, '更换封面'),
      (_BookAction.remove, '移除图书'),
    ];
    final i = await choices(
      context,
      menu.map((x) => x.$2).toList(),
      title: m['title'],
      danger: menu.length - 1,
    );
    if (i == null || !mounted || books[id] != m) return;
    switch (menu[i].$1) {
      case _BookAction.archive:
        await push(context, Stats(id, openRecord: _openStatsRecord));
        return;
      case _BookAction.notes:
        final result = await push<RowData>(context, BookNotes(id));
        if (mounted && result != null) await open(id, result);
        return;
      case _BookAction.rename:
        final old = m['title'] as String;
        final typed = await input(context, '修改书名', old);
        if (!mounted || typed == null || books[id] != m) return;
        final title = typed.trim().replaceAll(RegExp(r'[\r\n\t]+'), ' ');
        if (title.isEmpty || title == old) return;
        final oldFlag = m['customTitle'];
        m['title'] = title.characters.take(160).toString();
        m['customTitle'] = true;
        if (!persist()) {
          m['title'] = old;
          m['customTitle'] = oldFlag;
        }
        if (mounted) _setState(() {});
        return;
      case _BookAction.collection:
        final v = await input(context, '集合名称（留空移出）', m['group'] ?? '');
        if (!mounted || v == null || !identical(books[id], m)) return;
        final old = m['group'];
        if (old == v) return;
        m['group'] = v;
        if (!persist()) m['group'] = old;
        if (mounted) _setState(() {});
        return;
      case _BookAction.finish:
        final fields = [
          'done',
          'finishes',
          'pos',
          'posQuote',
          'epubSectionPosition',
        ];
        final old = {
          for (final key in fields)
            if (m.containsKey(key)) key: m[key],
        };
        if (m['done'] == null) {
          final day = dateKey(DateTime.now());
          m['done'] = day;
          final dates = List<dynamic>.of(m['finishes'] as List? ?? []);
          if (!dates.contains(day)) dates.add(day);
          m['finishes'] = dates;
        } else {
          m.remove('done');
          m['pos'] = 0;
          m.remove('posQuote');
          m.remove('epubSectionPosition');
        }
        if (!persist()) {
          for (final key in fields) {
            m.remove(key);
          }
          m.addAll(old);
          leafSound.play(Cue.error);
          leafHaptics.play(LeafHapticIntent.actionFailed);
        } else {
          leafSound.play(
            m['done'] == null ? Cue.toggle : Cue.success,
            const SoundPlayOptions(
              emphasis: Emphasis.subtle,
              direction: Direction.back,
            ),
          );
          leafHaptics.play(
            m['done'] == null
                ? LeafHapticIntent.switchOff
                : LeafHapticIntent.switchOn,
          );
        }
        if (mounted) _setState(() {});
        return;
      case _BookAction.cover:
        var chosen = await _chooseArtwork(context, id, hasOriginal: art);
        if (!mounted || chosen == null || books[id] != m) return;
        final fields = [
          'artCover',
          'original',
          'customCoverSelected',
          'customCoverHash',
        ];
        final previous = {for (final key in fields) key: m[key]};
        String? hash;
        if (chosen == _pickCustomCover) {
          try {
            hash = await _prepareCustomCover(id);
          } catch (e) {
            if (mounted)
              await message(
                context,
                e is FormatException ? e.message : '无法导入封面，请选择有效的图片',
              );
            return;
          }
          if (hash == null || !mounted || books[id] != m) return;
          chosen = _customCover;
        }
        for (final key in fields.take(3)) {
          m.remove(key);
        }
        if (hash != null) m['customCoverHash'] = hash;
        if (chosen == _originalCover) {
          m['original'] = true;
        } else if (chosen == _customCover) {
          m['customCoverSelected'] = true;
        } else if (chosen >= 0) {
          m['artCover'] = chosen;
        }
        if (!persist()) {
          for (final key in fields) {
            if (previous[key] == null) {
              m.remove(key);
            } else {
              m[key] = previous[key];
            }
          }
        } else if (hash != null && previous['customCoverHash'] != hash) {
          final old = _customCoverFile(id, previous);
          if (old != null) {
            try {
              await local(old).delete();
            } on FileSystemException {
              /* The current cover is committed. */
            }
          }
        }
        if (mounted) _setState(() {});
        return;
      case _BookAction.remove:
        if (await choices(
              context,
              ['移除文件，保留阅读档案'],
              title: '可通过重新导入相同文件恢复',
              danger: 0,
            ) !=
            0)
          return;
        m['hidden'] = true;
        if (!persist()) {
          m['hidden'] = false;
          leafSound.play(Cue.error);
          leafHaptics.play(LeafHapticIntent.actionFailed);
          return;
        }
        leafSound.play(
          Cue.close,
          const SoundPlayOptions(emphasis: Emphasis.strong),
        );
        leafHaptics.play(LeafHapticIntent.deleteConfirm);
        _removeOpenedBook(id);
        _parkedReaderLayout?.discardMeasuredPainters();
        _parkedReaderLayout = null;
        _hotFolioTable = null;
        if (local(id).existsSync()) await local(id).delete();
        _discardBookIndexes(id);
        if (mounted) _setState(() {});
        return;
    }
  }
}
