part of '../main.dart';

class Shelf extends StatefulWidget {
  const Shelf({super.key});
  @override
  State<Shelf> createState() => _Shelf();
}

class _Shelf extends State<Shelf> with WidgetsBindingObserver {
  String query = '', group = '';
  String lastQuery = '';
  bool busy = false, search = false;
  final _projection = ShelfProjection();
  final _importSignal = _ImportSignal();
  bool _externalDirty = false, _externalRunning = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    bridge.setMethodCallHandler((call) async {
      if (call.method == 'externalBooksReady') _requestExternal();
      if (call.method == 'systemAppearanceChanged')
        _applySystemAppearance(call.arguments);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _requestExternal();
      if (mounted) unawaited(_readNativeAppearance());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _requestExternal();
      unawaited(_readNativeAppearance());
    }
  }

  @override
  void didChangePlatformBrightness() => unawaited(_readNativeAppearance());

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    bridge.setMethodCallHandler(null);
    _importSignal.dispose();
    super.dispose();
  }

  Future<void> _openStatsRecord(String id, RowData record, bool bookmark) =>
      open(id, record, null, bookmark);

  final _backdrop = GlobalKey();
  int _tab = 0;
  final List<Widget?> _pages = List.filled(3, null);

  void _setState(VoidCallback fn) => setState(fn);

  void _select(int index) {
    if (index == _tab || busy) return;
    leafSound.play(
      Cue.select,
      SoundPlayOptions(
        direction: index > _tab ? Direction.forward : Direction.back,
      ),
    );
    leafHaptics.play(LeafHapticIntent.optionToggle);
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _tab = index);
  }

  @override
  Widget build(BuildContext context) {
    // Only rebuild the active projection. Keep inactive elements mounted
    // for their filter, scroll controller and local selection state.
    _pages[_tab] = switch (_tab) {
      1 => Stats(null, embedded: true, openRecord: _openStatsRecord),
      2 => _StatsRecords(embedded: true, openRecord: _openStatsRecord),
      _ => _library(context),
    };
    final dock = Builder(
      builder: (ctx) {
        final route = ModalRoute.of(ctx)?.secondaryAnimation;
        final content = BookDock(
          backdrop: _backdrop,
          index: _tab,
          onChanged: _select,
        );
        if (route == null || MediaQuery.disableAnimationsOf(ctx))
          return content;
        return SlideTransition(
          position: Tween(
            begin: Offset.zero,
            end: const Offset(0, 2.5),
          ).animate(route),
          child: content,
        );
      },
    );
    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _select(0);
      },
      child: CupertinoPageScaffold(
        resizeToAvoidBottomInset: false,
        child: Stack(
          fit: StackFit.expand,
          children: [
            DockBackdrop(
              key: _backdrop,
              child: IndexedStack(
                index: _tab,
                sizing: StackFit.expand,
                children: [
                  for (int i = 0; i < 3; i++)
                    TickerMode(
                      enabled: i == _tab,
                      child: _pages[i] ?? const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
            if (MediaQuery.viewInsetsOf(context).bottom == 0)
              Positioned.fill(
                child: SafeArea(
                  top: false,
                  minimum: const EdgeInsets.symmetric(horizontal: 16),
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 320),
                        child: dock,
                      ),
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: ValueListenableBuilder<_ImportPhase?>(
                valueListenable: _importSignal,
                builder: (_, phase, _) => _importOverlay(phase, busy),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _library(BuildContext c) {
    final projection = trace.Timeline.timeSync(
      'Lanjian.shelf.projection',
      () => _projection.resolve(
        books,
        _catalogRevision,
        settings['sort'] as int? ?? 1,
        query,
        group,
      ),
    );
    final (ids: ids, groups: groups, shown: shown) = projection;
    bool list = settings['list'] == true;

    Widget toolbarAction(
      LeafSymbol symbol,
      VoidCallback onPressed, {
      Cue? cue = Cue.tap,
    }) {
      final haptic = cue != null;
      final glyph = switch (symbol) {
        LeafSymbol.collections => LeafGlyph.stack,
        LeafSymbol.search => LeafGlyph.search,
        LeafSymbol.import => LeafGlyph.add,
        LeafSymbol.more => LeafGlyph.more,
        _ => throw ArgumentError.value(symbol),
      };
      return CupertinoButton(
        minimumSize: const Size.square(48),
        padding: EdgeInsets.zero,
        pressedOpacity: LeafMotion.pressOpacity,
        onPressed: () {
          if (cue != null) leafSound.play(cue);
          if (haptic) leafHaptics.play(LeafHapticIntent.buttonTap);
          onPressed();
        },
        child: LeafGlyphIcon(
          glyph,
          size: 24,
          color: LeafColors.brand,
          semanticLabel: symbol.label,
        ),
      );
    }

    Widget tile(String id) {
      var m = books[id];
      final length = m['length'] is int ? max(0, m['length'] as int) : 0;
      final saved = m['pos'];
      final offset = (saved is int ? saved : 0).clamp(0, length);
      final progress = m['done'] != null
          ? '已读完'
          : offset == 0
          ? '新书'
          : '${(100 * offset ~/ length).clamp(1, 100)}%';
      final more = icon(
        LeafSymbol.bookMore.data,
        LeafSymbol.bookMore.label,
        () {
          leafHaptics.play(LeafHapticIntent.buttonTap);
          manage(id);
        },
        size: LeafIconMetrics.inline,
        color: gray,
        cue: null,
      );
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        key: ValueKey('shelf-book-$id'),
        onTap: () {
          leafHaptics.play(LeafHapticIntent.buttonTap);
          open(id);
        },
        onLongPress: () {
          leafHaptics.play(LeafHapticIntent.longPress);
          manage(id);
        },
        child: list
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    SizedBox(width: 62, child: cover(id)),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          label(
                            m['title'],
                            bold: true,
                            size: 17,
                            color: null,
                            lines: 2,
                          ),
                          label(m['author'] ?? '', lines: 2),
                          shelfProgressLabel(progress),
                        ],
                      ),
                    ),
                    more,
                  ],
                ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    label: m['title'] as String,
                    child: ExcludeSemantics(child: cover(id)),
                  ),
                  Row(
                    key: ValueKey('shelf-progress-$id'),
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: shelfProgressLabel(progress)),
                      const SizedBox(width: 4),
                      more,
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
              ),
      );
    }

    return CupertinoPageScaffold(
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  LeafSpacing.gutter,
                  LeafSpacing.sm,
                  LeafSpacing.gutter,
                  0,
                ),
                child: Column(
                  children: [
                    LayoutBuilder(
                      builder: (context, constraints) {
                        const heading = Text(
                          '书库',
                          key: ValueKey('shelf-title'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: LeafTypography.heading,
                        );
                        final actions = <Widget>[
                          if (ids.isNotEmpty || group.isNotEmpty)
                            KeyedSubtree(
                              key: const ValueKey('shelf-collections'),
                              child: Semantics(
                                value: group.isEmpty
                                    ? '${shown.length} 本'
                                    : '$group，${shown.length} 本',
                                child: toolbarAction(
                                  LeafSymbol.collections,
                                  () async {
                                    final all = ['全部图书', ...groups];
                                    final current = group;
                                    final n = await choices(
                                      c,
                                      all,
                                      title:
                                          '${current.isEmpty ? '集合' : current} · ${shown.length} 本',
                                    );
                                    if (mounted && n != null) {
                                      setState(
                                        () => group = n == 0 ? '' : all[n],
                                      );
                                    }
                                  },
                                  cue: null,
                                ),
                              ),
                            ),
                          toolbarAction(
                            LeafSymbol.search,
                            () {
                              leafSound.play(
                                search ? Cue.close : Cue.open,
                                const SoundPlayOptions(
                                  emphasis: Emphasis.subtle,
                                ),
                              );
                              leafHaptics.play(
                                search
                                    ? LeafHapticIntent.switchOff
                                    : LeafHapticIntent.menuOpen,
                              );
                              lastQuery = '';
                              setState(() {
                                search = !search;
                                query = '';
                              });
                            },
                            cue: null,
                          ),
                          toolbarAction(LeafSymbol.import, open),
                          toolbarAction(LeafSymbol.more, options, cue: null),
                        ];
                        final headingWidth =
                            MediaQuery.textScalerOf(context).scale(28) * 2;
                        if (constraints.maxWidth <
                            headingWidth +
                                actions.length * LeafSpacing.target +
                                LeafSpacing.sm) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              heading,
                              Align(
                                alignment: Alignment.centerRight,
                                child: Wrap(
                                  alignment: WrapAlignment.end,
                                  children: actions,
                                ),
                              ),
                            ],
                          );
                        }
                        return Row(
                          children: [
                            const Expanded(child: heading),
                            const SizedBox(width: LeafSpacing.sm),
                            ...actions,
                          ],
                        );
                      },
                    ),
                    if (search)
                      CupertinoSearchTextField(
                        autofocus: true,
                        placeholder: '书名或作者',
                        onChanged: (v) {
                          leafSound.typing(lastQuery, v);
                          lastQuery = v;
                          setState(() => query = v);
                        },
                      ),
                  ],
                ),
              ),
            ),
            if (shown.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        ids.isEmpty
                            ? CupertinoIcons.book
                            : CupertinoIcons.search,
                        size: 56,
                        color: gray,
                      ),
                      const SizedBox(height: 18),
                      Text(
                        ids.isEmpty ? '书库为空' : '没有找到图书',
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      if (ids.isEmpty) ...[
                        label('EPUB、TXT 和 PDF'),
                        CupertinoButton(
                          onPressed: () {
                            leafSound.play(Cue.tap);
                            leafHaptics.play(LeafHapticIntent.buttonTap);
                            open();
                          },
                          child: const Text('导入图书'),
                        ),
                      ],
                      const SizedBox(height: 70),
                    ],
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.symmetric(
                  horizontal: LeafSpacing.gutter,
                  vertical: 8,
                ),
                sliver: SliverLayoutBuilder(
                  builder: (c, v) {
                    // Reserve a full tap target and room for scaled status text.
                    final minCell = max(
                      96.0,
                      MediaQuery.textScalerOf(c).scale(13) * 4 + 48,
                    );
                    final columns = max(
                      1,
                      ((v.crossAxisExtent + 24) / (minCell + 24)).floor(),
                    );
                    final n = list
                        ? 1
                        : (v.crossAxisExtent / 165).round().clamp(1, columns);
                    return SliverList.builder(
                      itemCount: (shown.length / n).ceil(),
                      itemBuilder: (_, r) => Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (int j = 0; j < n; j++) ...[
                            if (j > 0) const SizedBox(width: 24),
                            Expanded(
                              child: r * n + j < shown.length
                                  ? tile(shown[r * n + j])
                                  : const SizedBox(),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
            if (shown.isNotEmpty)
              SliverToBoxAdapter(
                child: SizedBox(height: 124 + MediaQuery.paddingOf(c).bottom),
              ),
          ],
        ),
      ),
    );
  }
}
