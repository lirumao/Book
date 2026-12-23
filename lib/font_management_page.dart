part of 'main.dart';

const _fontPreviewLines = '山川异域，风月同天。\n一字一句，皆见心境。';
const _fontLatinPreview = 'The quick brown fox 0123456789';
const _fontGlyphSample = '永和';
const _fontUiFallback = <String>['sans-serif'];

/// Local visual contract for the font manager. Light values are the reference
/// editorial palette; dark values reuse the app's existing semantic roles.
abstract final class _FontManagerTokens {
  static const gutter = 24.0;
  static const navHeight = 44.0;
  static const backIconSize = 22.0;
  static const navTitleSize = 16.0;
  static const importActionSize = 13.0;
  static const previewLabelSize = 12.0;
  static const previewSize = 22.0;
  static const previewLineHeight = 1.85;
  static const previewLetterSpacing = 1.4;
  static const latinPreviewSize = 13.0;
  static const usageSize = 11.0;
  static const categorySize = 13.0;
  static const categoryGap = 23.0;
  static const categoryHitHeight = 44.0;
  static const rowHeight = 66.0;
  static const glyphSize = 23.0;
  static const glyphWidth = 51.0;
  static const glyphGap = 16.0;
  static const nameSize = 14.0;
  static const infoSize = 11.0;
  static const nameInfoGap = 5.0;
  static const selectedIconSize = 19.0;
  static const dividerHeight = 0.5;

  static const accent = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF3267AD),
    darkColor: LeafPrimitiveColors.darkAccent,
  );
  static const hint = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF999DA5),
    darkColor: Color(0xFF8B8E94),
  );
  static const divider = CupertinoDynamicColor.withBrightness(
    color: Color(0xFFEFF0F2),
    darkColor: LeafPrimitiveColors.dividerDark,
  );
  static const text = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF17191C),
    darkColor: LeafPrimitiveColors.darkText,
  );
  static const secondary = CupertinoDynamicColor.withBrightness(
    color: Color(0xFF6F747C),
    darkColor: LeafPrimitiveColors.darkSecondary,
  );
  static const background = LeafSemanticCupertinoColors.appSurface;
}

enum _FontCategory { all, builtin, imported, manage }

class _FontListEntry {
  const _FontListEntry({
    required this.keyId,
    required this.rowKey,
    required this.fontId,
    required this.title,
    required this.subtitle,
    required this.previewFamily,
    required this.previewFallback,
    this.custom,
  });

  final String keyId;
  final Key rowKey;
  final String fontId;
  final String title;
  final String subtitle;
  final String previewFamily;
  final List<String> previewFallback;
  final CustomFontEntry? custom;

  bool get isImported => custom != null;
}

/// The font manager chrome always uses the bundled UI typeface; a reading
/// font is only applied to the preview block and each row's glyph sample.
TextStyle _fontUiStyle({
  required double fontSize,
  required Color color,
  FontWeight fontWeight = FontWeight.w400,
  double? height,
}) => TextStyle(
  fontFamily: defaultAppFontFamily,
  fontFamilyFallback: _fontUiFallback,
  fontSize: fontSize,
  fontWeight: fontWeight,
  color: color,
  height: height,
);

class FontManagementPage extends StatefulWidget {
  const FontManagementPage({super.key});

  @override
  State<FontManagementPage> createState() => _FontManagementPageState();
}

class _FontManagementPageState extends State<FontManagementPage> {
  bool _importing = false;
  bool _switching = false;
  _FontCategory _category = _FontCategory.all;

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
      leafSound.play(
        Cue.close,
        const SoundPlayOptions(emphasis: Emphasis.subtle),
      );
      leafHaptics.play(LeafHapticIntent.deleteConfirm);
      setState(() {});
    } else {
      leafSound.play(Cue.error);
      leafHaptics.play(LeafHapticIntent.actionFailed);
      await message(context, '删除字体失败，请稍后重试');
    }
  }

  List<_FontListEntry> _fontEntries(List<CustomFontEntry> customFonts) => [
    _FontListEntry(
      keyId: defaultAppFontId,
      rowKey: const ValueKey('builtin-font-noto-sans-sc'),
      fontId: defaultAppFontId,
      title: defaultAppFontLabel,
      subtitle: 'Noto Sans SC · 内置',
      previewFamily: defaultAppFontFamily,
      previewFallback: const ['sans-serif'],
    ),
    const _FontListEntry(
      keyId: 'sans',
      rowKey: ValueKey('builtin-font-sans'),
      fontId: 'sans',
      title: '系统黑体',
      subtitle: '设备默认无衬线字体',
      previewFamily: 'sans-serif',
      previewFallback: [defaultAppFontFamily],
    ),
    const _FontListEntry(
      keyId: 'serif',
      rowKey: ValueKey('builtin-font-serif'),
      fontId: 'serif',
      title: '系统宋体',
      subtitle: '设备默认衬线字体',
      previewFamily: 'serif',
      previewFallback: [defaultAppFontFamily, 'sans-serif'],
    ),
    for (final entry in customFonts)
      _FontListEntry(
        keyId: entry.id,
        rowKey: ValueKey('custom-font-row-${entry.id}'),
        fontId: entry.fontId,
        title: entry.name,
        subtitle: [
          entry.extension.toUpperCase(),
          if (entry.sizeBytes > 0) _formatBytes(entry.sizeBytes),
        ].join(' · '),
        previewFamily: entry.family,
        previewFallback: const [defaultAppFontFamily, 'sans-serif'],
        custom: entry,
      ),
  ];

  List<_FontListEntry> _visibleEntries(List<_FontListEntry> entries) {
    return switch (_category) {
      _FontCategory.all || _FontCategory.manage => entries,
      _FontCategory.builtin => [
        for (final entry in entries)
          if (!entry.isImported) entry,
      ],
      _FontCategory.imported => [
        for (final entry in entries)
          if (entry.isImported) entry,
      ],
    };
  }

  Widget _buildNavigationBar(
    BuildContext context,
    Color textColor,
    Color accent,
  ) {
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: SizedBox(
        height: _FontManagerTokens.navHeight,
        child: Stack(
          children: [
            Positioned.fill(
              child: Center(
                child: Text(
                  '字体管理',
                  key: const ValueKey('font-page-title'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _fontUiStyle(
                    fontSize: _FontManagerTokens.navTitleSize,
                    fontWeight: FontWeight.w600,
                    color: textColor,
                    height: 1.25,
                  ),
                ),
              ),
            ),
            Positioned(
              left: 13,
              top: 0,
              child: CupertinoButton(
                key: const ValueKey('font-back-action'),
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, _FontManagerTokens.navHeight),
                pressedOpacity: 0.45,
                onPressed: () => Navigator.maybePop(context),
                child: SizedBox.square(
                  dimension: _FontManagerTokens.navHeight,
                  child: Center(
                    child: Icon(
                      CupertinoIcons.back,
                      size: _FontManagerTokens.backIconSize,
                      color: textColor,
                      semanticLabel: '返回',
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 14,
              top: 0,
              child: _importing
                  ? const SizedBox(
                      height: _FontManagerTokens.navHeight,
                      child: Center(
                        child: CupertinoActivityIndicator(
                          key: ValueKey('font-import-progress'),
                          radius: 8,
                        ),
                      ),
                    )
                  : CupertinoButton(
                      key: const ValueKey('font-import-action'),
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(44, _FontManagerTokens.navHeight),
                      pressedOpacity: 0.45,
                      onPressed: _switching ? null : _handleImport,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          '导入',
                          key: const ValueKey('font-import-label'),
                          style: _fontUiStyle(
                            fontSize: _FontManagerTokens.importActionSize,
                            fontWeight: FontWeight.w500,
                            color: accent,
                            height: 1.25,
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreview({
    required String currentLabel,
    required String currentFamily,
    required List<String> currentFallback,
    required Color textColor,
    required Color secondary,
    required Color hint,
    required Color accent,
    required Color divider,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '阅读预览',
              style: _fontUiStyle(
                fontSize: _FontManagerTokens.previewLabelSize,
                fontWeight: FontWeight.w500,
                color: hint,
                height: 1.3,
              ),
            ),
            const SizedBox(width: LeafSpacing.sm),
            Expanded(
              child: Text(
                currentLabel,
                key: const ValueKey('font-current-label'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: _fontUiStyle(
                  fontSize: _FontManagerTokens.previewLabelSize,
                  fontWeight: FontWeight.w500,
                  color: accent,
                  height: 1.3,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              _fontPreviewLines,
              key: const ValueKey('font-preview-text'),
              maxLines: 2,
              softWrap: false,
              style: TextStyle(
                fontFamily: currentFamily,
                fontFamilyFallback: currentFallback,
                fontSize: _FontManagerTokens.previewSize,
                fontWeight: FontWeight.w400,
                height: _FontManagerTokens.previewLineHeight,
                letterSpacing: _FontManagerTokens.previewLetterSpacing,
                color: textColor,
              ),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: Text(
                _fontLatinPreview,
                key: const ValueKey('font-latin-preview'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: currentFamily,
                  fontFamilyFallback: currentFallback,
                  fontSize: _FontManagerTokens.latinPreviewSize,
                  fontWeight: FontWeight.w400,
                  height: 1.4,
                  color: secondary,
                ),
              ),
            ),
            const SizedBox(width: LeafSpacing.sm),
            Text(
              '使用中',
              key: const ValueKey('font-usage-status'),
              style: _fontUiStyle(
                fontSize: _FontManagerTokens.usageSize,
                fontWeight: FontWeight.w500,
                color: accent,
                height: 1.3,
              ),
            ),
          ],
        ),
        const SizedBox(height: 26),
        Container(
          key: const ValueKey('font-section-divider'),
          height: _FontManagerTokens.dividerHeight,
          color: divider,
        ),
      ],
    );
  }

  Widget _buildCategories(Color accent, Color secondary) {
    const categories = [
      (_FontCategory.all, 'all', '全部字体'),
      (_FontCategory.builtin, 'builtin', '内置'),
      (_FontCategory.imported, 'imported', '已导入'),
      (_FontCategory.manage, 'manage', '管理'),
    ];
    return Wrap(
      spacing: _FontManagerTokens.categoryGap,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (category, keyName, label) in categories)
          Builder(
            builder: (context) {
              final selected = _category == category;
              return CupertinoButton(
                key: ValueKey('font-category-$keyName'),
                padding: EdgeInsets.zero,
                minimumSize: const Size(
                  0,
                  _FontManagerTokens.categoryHitHeight,
                ),
                pressedOpacity: 0.55,
                onPressed: () {
                  if (_category != category) {
                    setState(() => _category = category);
                  }
                },
                child: SizedBox(
                  height: _FontManagerTokens.categoryHitHeight,
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      label,
                      key: ValueKey('font-category-label-$keyName'),
                      style: _fontUiStyle(
                        fontSize: _FontManagerTokens.categorySize,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: selected ? accent : secondary,
                        height: 1.25,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildFontRow({
    required _FontListEntry entry,
    required bool selected,
    required bool showDelete,
    required Color textColor,
    required Color hint,
    required Color accent,
    required Color destructive,
  }) {
    final custom = entry.custom;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.8,
      child: SizedBox(
        key: entry.rowKey,
        height: _FontManagerTokens.rowHeight,
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                button: true,
                selected: selected,
                child: CupertinoButton(
                  key: ValueKey('font-select-${entry.keyId}'),
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, _FontManagerTokens.rowHeight),
                  pressedOpacity: 0.55,
                  alignment: Alignment.centerLeft,
                  onPressed: () => _handleSelect(entry.fontId),
                  child: SizedBox(
                    height: _FontManagerTokens.rowHeight,
                    child: Row(
                      children: [
                        SizedBox(
                          width: _FontManagerTokens.glyphWidth,
                          child: Text(
                            _fontGlyphSample,
                            key: ValueKey('font-glyph-${entry.keyId}'),
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.clip,
                            textScaler: TextScaler.noScaling,
                            style: TextStyle(
                              fontFamily: entry.previewFamily,
                              fontFamilyFallback: entry.previewFallback,
                              fontSize: _FontManagerTokens.glyphSize,
                              fontWeight: FontWeight.w400,
                              height: 1.25,
                              color: textColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: _FontManagerTokens.glyphGap),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entry.title,
                                key: ValueKey('font-name-${entry.keyId}'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _fontUiStyle(
                                  fontSize: _FontManagerTokens.nameSize,
                                  fontWeight: FontWeight.w500,
                                  color: textColor,
                                  height: 1.25,
                                ),
                              ),
                              const SizedBox(
                                height: _FontManagerTokens.nameInfoGap,
                              ),
                              Text(
                                entry.subtitle,
                                key: ValueKey('font-subtitle-${entry.keyId}'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _fontUiStyle(
                                  fontSize: _FontManagerTokens.infoSize,
                                  color: hint,
                                  height: 1.25,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (selected) ...[
              const SizedBox(width: LeafSpacing.xs),
              Icon(
                CupertinoIcons.check_mark,
                key: ValueKey('font-selected-${entry.keyId}'),
                size: _FontManagerTokens.selectedIconSize,
                color: accent,
                semanticLabel: '当前选中',
              ),
            ],
            if (showDelete && custom != null) ...[
              if (selected) const SizedBox(width: LeafSpacing.xxs),
              CupertinoButton(
                key: ValueKey('custom-font-delete-${custom.id}'),
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 44),
                pressedOpacity: 0.55,
                onPressed: () => _handleDelete(custom),
                child: Icon(
                  CupertinoIcons.trash,
                  size: _FontManagerTokens.selectedIconSize,
                  color: destructive,
                  semanticLabel: '删除${entry.title}',
                ),
              ),
            ],
          ],
        ),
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
      final textColor = CupertinoDynamicColor.resolve(
        _FontManagerTokens.text,
        context,
      );
      final secondary = CupertinoDynamicColor.resolve(
        _FontManagerTokens.secondary,
        context,
      );
      final hint = CupertinoDynamicColor.resolve(
        _FontManagerTokens.hint,
        context,
      );
      final accent = CupertinoDynamicColor.resolve(
        _FontManagerTokens.accent,
        context,
      );
      final divider = CupertinoDynamicColor.resolve(
        _FontManagerTokens.divider,
        context,
      );
      final background = CupertinoDynamicColor.resolve(
        _FontManagerTokens.background,
        context,
      );
      final destructive = CupertinoDynamicColor.resolve(
        LeafColors.destructive,
        context,
      );
      final entries = _fontEntries(customFonts);
      final visibleEntries = _visibleEntries(entries);
      final managing = _category == _FontCategory.manage;

      return CupertinoPageScaffold(
        backgroundColor: background,
        child: DefaultTextStyle.merge(
          style: const TextStyle(
            fontFamily: defaultAppFontFamily,
            fontFamilyFallback: _fontUiFallback,
          ),
          child: SafeArea(
            child: Column(
              children: [
                _buildNavigationBar(context, textColor, accent),
                Expanded(
                  child: CustomScrollView(
                    key: const ValueKey('font-scroll-view'),
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(
                          _FontManagerTokens.gutter,
                          28,
                          _FontManagerTokens.gutter,
                          0,
                        ),
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildPreview(
                                currentLabel: currentLabel,
                                currentFamily: currentFamily,
                                currentFallback: currentFallback,
                                textColor: textColor,
                                secondary: secondary,
                                hint: hint,
                                accent: accent,
                                divider: divider,
                              ),
                              const SizedBox(height: 14),
                              _buildCategories(accent, secondary),
                            ],
                          ),
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(
                          _FontManagerTokens.gutter,
                          0,
                          _FontManagerTokens.gutter,
                          LeafSpacing.xl,
                        ),
                        sliver: SliverList(
                          delegate: SliverChildBuilderDelegate(
                            (context, index) => Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _buildFontRow(
                                  entry: visibleEntries[index],
                                  selected:
                                      visibleEntries[index].fontId == currentId,
                                  showDelete: managing,
                                  textColor: textColor,
                                  hint: hint,
                                  accent: accent,
                                  destructive: destructive,
                                ),
                                if (index < visibleEntries.length - 1)
                                  Container(
                                    key: ValueKey('font-row-divider-$index'),
                                    height: _FontManagerTokens.dividerHeight,
                                    color: divider,
                                  ),
                              ],
                            ),
                            childCount: visibleEntries.length,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
