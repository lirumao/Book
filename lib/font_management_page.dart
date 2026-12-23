part of 'main.dart';

const _fontPreviewParagraph =
    '岁月如流，书页常新。山川异域，风月同天；一字一句之间，见墨韵、见留白，亦见心境。Book 2026 · 0123456789';

class FontManagementPage extends StatefulWidget {
  const FontManagementPage({super.key});

  @override
  State<FontManagementPage> createState() => _FontManagementPageState();
}

class _FontManagementPageState extends State<FontManagementPage> {
  bool _importing = false;
  bool _switching = false;

  @override
  void initState() {
    super.initState();
    unawaited(_preloadCustomFonts());
  }

  Future<void> _preloadCustomFonts() async {
    await customFontStore.ensureAllRegistered();
    if (mounted) setState(() {});
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _handleImport() async {
    if (_importing || _switching) return;
    setState(() => _importing = true);
    String? errorText;
    try {
      final entry = await customFontStore.pickAndImport(
        selectAfterImport: true,
      );
      if (!mounted || entry == null) return;
      leafSound.play(Cue.success);
      leafHaptics.play(LeafHapticIntent.importSuccess);
    } on FontValidationException catch (e) {
      leafSound.play(Cue.error);
      leafHaptics.play(LeafHapticIntent.actionFailed);
      errorText = e.message;
    } on PlatformException catch (e) {
      leafSound.play(Cue.error);
      leafHaptics.play(LeafHapticIntent.actionFailed);
      errorText = e.message?.trim().isNotEmpty == true
          ? e.message!
          : '无法导入所选字体文件';
    } catch (_) {
      leafSound.play(Cue.error);
      leafHaptics.play(LeafHapticIntent.actionFailed);
      errorText = '字体文件无效或导入失败';
    } finally {
      if (mounted) setState(() => _importing = false);
    }
    if (errorText != null && mounted) {
      await message(context, errorText);
    }
  }

  Future<void> _handleSelect(String fontId) async {
    if (_importing || _switching) return;
    if (activeFontId(settings) == fontId) return;
    setState(() => _switching = true);
    try {
      final ok = await customFontStore.selectFont(fontId);
      if (!mounted) return;
      if (ok) {
        leafSound.play(Cue.select);
        leafHaptics.play(LeafHapticIntent.optionToggle);
        setState(() {});
      } else {
        leafSound.play(Cue.error);
        leafHaptics.play(LeafHapticIntent.actionFailed);
        await message(context, '切换字体失败，请检查文件是否完整');
      }
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  Future<void> _handleDelete(CustomFontEntry entry) async {
    if (_importing || _switching) return;
    final confirmed = await choices(
      context,
      const ['删除字体'],
      title: '删除「${entry.name}」？若正在使用，将自动回退为$defaultAppFontLabel。',
      danger: 0,
    );
    if (confirmed != 0 || !mounted) return;
    final ok = await customFontStore.deleteCustomFont(entry.id);
    if (!mounted) return;
    if (ok) {
      leafSound.play(Cue.close, const SoundPlayOptions(emphasis: Emphasis.subtle));
      leafHaptics.play(LeafHapticIntent.deleteConfirm);
      setState(() {});
    } else {
      leafSound.play(Cue.error);
      leafHaptics.play(LeafHapticIntent.actionFailed);
      await message(context, '删除字体失败，请稍后重试');
    }
  }

  Widget _buildFontRow({
    required Key rowKey,
    required String title,
    required String subtitle,
    required String previewFamily,
    required List<String> previewFallback,
    required bool selected,
    required VoidCallback onTap,
    Widget? trailingExtra,
  }) {
    final muted = CupertinoDynamicColor.resolve(LeafColors.muted, context);
    final brand = CupertinoDynamicColor.resolve(LeafColors.brand, context);
    return CupertinoListTile.notched(
      key: rowKey,
      onTap: onTap,
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: previewFamily,
          fontFamilyFallback: previewFallback,
          fontSize: 17,
          fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
        ),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: previewFamily,
          fontFamilyFallback: previewFallback,
          fontSize: 13,
          color: muted,
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (selected)
            Icon(
              CupertinoIcons.checkmark_alt,
              size: 20,
              color: brand,
              semanticLabel: '当前选中',
            ),
          if (trailingExtra != null) ...[
            if (selected) const SizedBox(width: 8),
            trailingExtra,
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: _appearanceRevision,
    builder: (context, _, __) {
      final currentId = activeFontId(settings);
      final currentFamily = appFontFamily(settings);
      final currentFallback = appFontFallback(settings);
      final currentLabel = readerFontLabel(settings);
      final customFonts = customFontEntries(settings);
      final surface = CupertinoDynamicColor.resolve(LeafColors.surface, context);
      final border = CupertinoDynamicColor.resolve(LeafColors.border, context);
      final muted = CupertinoDynamicColor.resolve(LeafColors.muted, context);
      final destructive = CupertinoDynamicColor.resolve(
        LeafColors.destructive,
        context,
      );

      return CupertinoPageScaffold(
        navigationBar: CupertinoNavigationBar(
          middle: const Text('字体管理'),
          trailing: _importing
              ? const CupertinoActivityIndicator()
              : CupertinoButton(
                  key: const ValueKey('font-import-action'),
                  padding: EdgeInsets.zero,
                  onPressed: _handleImport,
                  child: const Text('导入字体'),
                ),
        ),
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.only(bottom: LeafSpacing.xl),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  LeafSpacing.md,
                  LeafSpacing.md,
                  LeafSpacing.md,
                  LeafSpacing.xs,
                ),
                child: Container(
                  key: const ValueKey('font-preview-card'),
                  padding: const EdgeInsets.all(LeafSpacing.md),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: border, width: 0.5),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '当前字体',
                            style: TextStyle(fontSize: 13, color: muted),
                          ),
                          const SizedBox(width: LeafSpacing.xs),
                          Expanded(
                            child: Text(
                              currentLabel,
                              key: const ValueKey('font-current-label'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                fontFamily: currentFamily,
                                fontFamilyFallback: currentFallback,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: LeafSpacing.sm),
                      Text(
                        _fontPreviewParagraph,
                        key: const ValueKey('font-preview-text'),
                        style: TextStyle(
                          fontFamily: currentFamily,
                          fontFamilyFallback: currentFallback,
                          fontSize: 17,
                          height: 1.65,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              CupertinoListSection.insetGrouped(
                header: const Text('内置字体'),
                children: [
                  _buildFontRow(
                    rowKey: const ValueKey('builtin-font-noto-sans-sc'),
                    title: '$defaultAppFontLabel（默认）',
                    subtitle: 'Noto Sans SC · SIL OFL 1.1 · 岁月如流，书页常新',
                    previewFamily: defaultAppFontFamily,
                    previewFallback: const ['sans-serif'],
                    selected: currentId == defaultAppFontId,
                    onTap: () => _handleSelect(defaultAppFontId),
                  ),
                  _buildFontRow(
                    rowKey: const ValueKey('builtin-font-sans'),
                    title: '系统黑体',
                    subtitle: '设备默认无衬线字体 · 岁月如流，书页常新',
                    previewFamily: 'sans-serif',
                    previewFallback: const [defaultAppFontFamily],
                    selected: currentId == 'sans',
                    onTap: () => _handleSelect('sans'),
                  ),
                  _buildFontRow(
                    rowKey: const ValueKey('builtin-font-serif'),
                    title: '系统宋体',
                    subtitle: '设备默认衬线字体 · 岁月如流，书页常新',
                    previewFamily: 'serif',
                    previewFallback: const [defaultAppFontFamily, 'sans-serif'],
                    selected: currentId == 'serif',
                    onTap: () => _handleSelect('serif'),
                  ),
                ],
              ),
              CupertinoListSection.insetGrouped(
                header: const Text('已导入字体'),
                footer: Text(
                  '支持导入本机 .ttf / .otf 字体文件，仅保存在应用私有目录。切换后立即作用于阅读页与全局界面；缺字自动回退至$defaultAppFontLabel。',
                  style: TextStyle(fontSize: 12.5, color: muted),
                ),
                children: customFonts.isEmpty
                    ? [
                        CupertinoListTile.notched(
                          key: const ValueKey('font-import-empty-button'),
                          leading: Icon(
                            CupertinoIcons.add_circled,
                            color: CupertinoDynamicColor.resolve(
                              LeafColors.brand,
                              context,
                            ),
                          ),
                          title: const Text('导入本地字体 (.ttf / .otf)'),
                          subtitle: Text(
                            '从文件管理器选择字体文件，仅在本机保存',
                            style: TextStyle(fontSize: 13, color: muted),
                          ),
                          onTap: _handleImport,
                        ),
                      ]
                    : [
                        for (final entry in customFonts)
                          _buildFontRow(
                            rowKey: ValueKey('custom-font-row-${entry.id}'),
                            title: entry.name,
                            subtitle:
                                '春风拂槛露华浓 · ${entry.extension.toUpperCase()}${entry.sizeBytes > 0 ? ' · ${_formatBytes(entry.sizeBytes)}' : ''}',
                            previewFamily: entry.family,
                            previewFallback: const [
                              defaultAppFontFamily,
                              'sans-serif',
                            ],
                            selected: currentId == entry.fontId,
                            onTap: () => _handleSelect(entry.fontId),
                            trailingExtra: CupertinoButton(
                              key: ValueKey('custom-font-delete-${entry.id}'),
                              minimumSize: const Size.square(36),
                              padding: EdgeInsets.zero,
                              onPressed: () => _handleDelete(entry),
                              child: Icon(
                                CupertinoIcons.trash,
                                size: 19,
                                color: destructive,
                                semanticLabel: '删除${entry.name}',
                              ),
                            ),
                          ),
                      ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
