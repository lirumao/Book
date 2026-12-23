part of '../main.dart';

extension _ReaderPanel on _Reader {
  Future<void> panel(
    int which, {
    String initialSearch = '',
    bool initialBookmarks = false,
  }) async {
    if (!idle) return;
    if (which == 1) {
      await _openAnnotationDashboard();
      return;
    }
    tick(end: true);
    menu = true;
    final l = layout!;
    final entrySettings = which == 3 ? Map<String, dynamic>.of(settings) : null;
    // Freeze the units for the life of this sheet so an idle pagination
    // completion cannot move a slider under the finger.
    _folioPanel = which == 0 || which == 2;
    if (_folioPanel) warm(l);
    final frozenFolios = which == 4 ? _finishedFolios(l) : null;
    final exactProgress = frozenFolios != null;
    final progressMaximum = exactProgress ? frozenFolios.length - 1 : b.length;
    final visible = _visibleOffset.clamp(0, b.length);
    double index = (exactProgress ? b.pageAt(frozenFolios, visible) : visible)
            .toDouble(),
        brightness = .65;
    var showingBookmarks = initialBookmarks;
    var pickedBookmark = false;
    var progressTick = index.round();
    final result = await _bookPanel<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          void change(String key, dynamic value) {
            update(() {
              settings[key] = value;
            });
          }

          Widget slide(
            String title,
            String k,
            double fallback,
            double low,
            double high,
          ) {
            final value = (settings[k] ?? fallback).toDouble();
            return _ReadingSliderRow(
              title: title,
              value: value,
              display: switch (k) {
                'size' || 'margin' => value.toStringAsFixed(0),
                'height' => value.toStringAsFixed(2),
                _ => value.toStringAsFixed(1),
              },
              min: low,
              max: high,
              onChanged: (v) => change(k, v),
            );
          }

          return Container(
            height: MediaQuery.sizeOf(ctx).height * .77,
            padding: EdgeInsets.fromLTRB(
              LeafSpacing.gutter,
              LeafSpacing.sm,
              LeafSpacing.gutter,
              MediaQuery.viewInsetsOf(ctx).bottom,
            ),
            decoration: _panelSurface(ctx),
            child: SafeArea(
              top: false,
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          which == 0 && showingBookmarks
                              ? '书签'
                              : [
                                  '目录',
                                  '高亮与批注',
                                  '搜索书中内容',
                                  '主题与设置',
                                  '阅读进度',
                                ][which],
                          style: LeafTypography.sheetTitle,
                        ),
                      ),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('完成'),
                      ),
                    ],
                  ),
                  if (which == 2)
                    Expanded(
                      child: b.pdf > 0
                          ? _PdfSearch(
                              widget.id,
                              b.pdf,
                              (page) => Navigator.pop(ctx, page),
                            )
                          : _ReaderSearchResults(
                              id: widget.id,
                              text: b.text,
                              initialSearch: initialSearch,
                              pageLabel: (offset) => _chapterFolio(l, offset),
                              chapterLabel: (offset) =>
                                  chapterAt(b.navigation, offset),
                              onOpen: (offset) => Navigator.pop(ctx, offset),
                            ),
                    ),
                  if (which == 0) ...[
                    if (b.pdf == 0)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: CupertinoSlidingSegmentedControl<bool>(
                          groupValue: showingBookmarks,
                          children: const {
                            false: Padding(
                              padding: EdgeInsets.symmetric(horizontal: 20),
                              child: Text('章节'),
                            ),
                            true: Padding(
                              padding: EdgeInsets.symmetric(horizontal: 20),
                              child: Text('书签'),
                            ),
                          },
                          onValueChanged: (next) {
                            if (next != null) {
                              leafSound.play(
                                Cue.select,
                                SoundPlayOptions(
                                  emphasis: Emphasis.subtle,
                                  direction: next
                                      ? Direction.forward
                                      : Direction.back,
                                ),
                              );
                              leafHaptics.play(LeafHapticIntent.optionToggle);
                              update(() => showingBookmarks = next);
                            }
                          },
                        ),
                      ),
                    Expanded(
                      child: showingBookmarks
                          ? _BookmarkPane(
                              book: b,
                              identity: widget.id,
                              record: m,
                              open: (offset) {
                                pickedBookmark = true;
                                Navigator.pop(ctx, offset);
                              },
                              remove: _removeBookmarks,
                            )
                          : ValueListenableBuilder<int>(
                              valueListenable: _folioChanges,
                              builder: (_, __, ___) => _ReaderToc(
                                index: b.navigation,
                                offset: visible,
                                pageLabel: (offset) => _chapterFolio(l, offset),
                                open: (offset) => Navigator.pop(ctx, offset),
                              ),
                            ),
                    ),
                  ],
                  if (which == 4 && b.pdf > 0)
                    CupertinoButton(
                      onPressed: () {
                        leafSound.play(Cue.select, const SoundPlayOptions(emphasis: Emphasis.subtle));
                        leafHaptics.play(LeafHapticIntent.buttonTap);
                        Navigator.pop(ctx, -2);
                      },
                      child: const Text('书签'),
                    ),
                  if (which == 4)
                    Expanded(
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Center(
                              child: Text(
                                exactProgress
                                    ? '第 ${index.round() + 1} 页，共 ${frozenFolios.length} 页'
                                    : '${(progressMaximum == 0 ? 0.0 : index * 100 / progressMaximum).toStringAsFixed(1)}% · 按正文位置',
                              ),
                            ),
                            CupertinoSlider(
                              value: index,
                              max: max(1, progressMaximum).toDouble(),
                              onChanged: progressMaximum == 0
                                  ? null
                                  : (v) {
                                      final tick = v.round();
                                      if (tick != progressTick) {
                                        progressTick = tick;
                                        leafHaptics.play(
                                          LeafHapticIntent.sliderTick,
                                        );
                                      }
                                      update(() => index = v);
                                    },
                            ),
                            CupertinoButton(
                              onPressed: () {
                                leafSound.play(Cue.navigate);
                                leafHaptics.play(LeafHapticIntent.chapterJump);
                                Navigator.pop(
                                  ctx,
                                  exactProgress
                                      ? frozenFolios[index.round()]
                                      : index.round(),
                                );
                              },
                              child: const Text('跳转'),
                            ),
                            if (b.pdf > 0)
                              CupertinoButton(
                                onPressed: () {
                                  leafSound.play(Cue.select, const SoundPlayOptions(emphasis: Emphasis.subtle));
                                  leafHaptics.play(LeafHapticIntent.buttonTap);
                                  Navigator.pop(ctx, -1);
                                },
                                child: const Text('搜索 PDF 文字'),
                              ),
                          ],
                        ),
                      ),
                    ),
                  if (which == 3)
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.only(
                          top: LeafSpacing.xs,
                          bottom: LeafSpacing.md,
                        ),
                        children: [
                          Container(
                            margin: const EdgeInsets.symmetric(vertical: 12),
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: _effectivePaper,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: CupertinoColors.systemGrey4,
                              ),
                            ),
                            child: Text(
                              '岁月如流，书页常新。',
                              style: TextStyle(
                                color: bookReaderInk(_effectivePaper),
                                fontFamily: readerFamily(settings),
                                fontFamilyFallback: readerFontFallback(settings),
                                fontSize: (settings['size'] ?? 19).toDouble(),
                                height: (settings['height'] ?? 1.68).toDouble(),
                                fontWeight: settings['bold'] == true
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                          ),
                          _ReadingPaperChoices(
                            selected: settings['paper'] as int? ?? -1,
                            onSelected: (i) {
                              if (i < 0) {
                                update(() => settings.remove('paper'));
                              } else {
                                change('paper', i);
                              }
                            },
                          ),
                          const SizedBox(height: 16),
                          _ReadingModes(
                            selected: settings['mode'] ?? 0,
                            onSelected: (i) => change('mode', i),
                          ),
                          _ReadingSliderRow(
                            title: '亮度',
                            value: brightness,
                            display: '${(brightness * 100).round()}%',
                            min: .08,
                            max: 1,
                            onChanged: (v) {
                              update(() => brightness = v);
                              bridge.invokeMethod('light', v);
                            },
                          ),
                          if (b.pdf == 0) ...[
                            CupertinoListTile(
                              key: const ValueKey('reader-font-row'),
                              padding: EdgeInsets.zero,
                              title: const Text('字体'),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 180,
                                    ),
                                    child: Text(
                                      readerFontLabel(settings),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(
                                    CupertinoIcons.chevron_forward,
                                    size: 16,
                                  ),
                                ],
                              ),
                              onTap: () async {
                                await push(ctx, const FontManagementPage());
                                if (!mounted || !ctx.mounted) return;
                                update(() {});
                              },
                            ),
                            Row(
                              children: [
                                const Text('粗体'),
                                const Spacer(),
                                CupertinoSwitch(
                                  value: settings['bold'] == true,
                                  onChanged: (v) {
                                    leafSound.play(
                                      Cue.toggle,
                                      SoundPlayOptions(
                                        direction: v
                                            ? Direction.forward
                                            : Direction.back,
                                      ),
                                    );
                                    leafHaptics.play(
                                      v
                                          ? LeafHapticIntent.switchOn
                                          : LeafHapticIntent.switchOff,
                                    );
                                    change('bold', v);
                                  },
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                const Text('交互音效'),
                                const Spacer(),
                                CupertinoSwitch(
                                  key: const ValueKey('reading-sound'),
                                  value: leafSound.enabled,
                                  onChanged: (v) {
                                    if (!_storeSoundEnabled(v)) return;
                                    update(() {});
                                    leafHaptics.play(
                                      v
                                          ? LeafHapticIntent.switchOn
                                          : LeafHapticIntent.switchOff,
                                    );
                                    leafSound.play(
                                      Cue.select,
                                      const SoundPlayOptions(
                                        emphasis: Emphasis.subtle,
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                            slide('字号', 'size', 19, 13, 32),
                            slide('行距', 'height', 1.68, 1.25, 2.2),
                            slide('字距', 'letter', 0, 0, 4),
                            slide('词距', 'word', 0, 0, 10),
                            slide('页边距', 'margin', 24, 14, 46),
                            CupertinoListTile(
                              padding: EdgeInsets.zero,
                              title: const Text('首行缩进'),
                              trailing: Text(switch (settings['indent'] ?? -1) {
                                -1 => '跟随原书',
                                0 => '无缩进',
                                final d => '$d 字符',
                              }),
                              onTap: () async {
                                final v = await choices(ctx, const [
                                  '跟随原书',
                                  '无缩进',
                                  '1 字符',
                                  '2 字符',
                                  '3 字符',
                                  '4 字符',
                                ], title: '首行缩进');
                                if (v != null && ctx.mounted && mounted) {
                                  change('indent', v - 1);
                                }
                              },
                            ),
                          ],
                          CupertinoButton(
                            onPressed: () {
                              leafSound.play(
                                Cue.close,
                                const SoundPlayOptions(emphasis: Emphasis.subtle),
                              );
                              update(() {
                                final oldFont = activeFontId(settings);
                                settings.removeWhere(
                                  (k, v) => ![
                                    'sort',
                                    'list',
                                    'daily',
                                    'annual',
                                    'appearance',
                                    customFontsSettingsKey,
                                    _soundEnabledKey,
                                    _soundThemeKey,
                                    _soundVolumeKey,
                                    _hapticEnabledKey,
                                    _hapticStrengthKey,
                                  ].contains(k),
                                );
                                if (oldFont != activeFontId(settings)) {
                                  _appearanceRevision.value++;
                                }
                              });
                            },
                            child: const Text('还原主题'),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
    menu = false;
    _folioPanel = false;
    if (!mounted) return;
    if (exiting) return;
    if (layout != null) warm(layout!);
    if (entrySettings != null) {
      final current = layout!;
      final reflow =
          (settings['mode'] == 2 && current.windowed) ||
          _typographyKeys.any((k) => current.style[k] != settings[k]) ||
          readerFamily(current.style) != readerFamily(settings);
      final paint = current.paper != _effectivePaper;
      if (!mapEquals(entrySettings, settings)) queueProgress();
      if (entrySettings['mode'] != settings['mode'] && !reflow) {
        _bindScroll(current, page, _visibleOffset);
      }
      if (reflow) {
        await reload(reflow: true);
      } else if (paint) {
        await _repaintForPaper();
      } else {
        _setState(() {});
        begin();
        _scheduleFrames(current, page, epoch);
      }
    } else if (which == 4 && b.pdf > 0 && result == -2) {
      await panel(0, initialBookmarks: true);
    } else if (which == 4 && b.pdf > 0 && result == -1) {
      await panel(2);
    } else if (result != null &&
        (which != 4 || result != (exactProgress ? l.starts[page] : visible))) {
      leafSound.play(
        Cue.navigate,
        SoundPlayOptions(
          emphasis: Emphasis.subtle,
          direction: result > visible ? Direction.forward : Direction.back,
        ),
      );
      leafHaptics.play(LeafHapticIntent.chapterJump);
      await reload(pos: result, peek: pickedBookmark ? false : null);
    } else {
      begin();
      _scheduleFrames(layout!, page, epoch);
    }
  }
}
