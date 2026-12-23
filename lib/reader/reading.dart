part of '../main.dart';

// Color tokens sampled from two Apple Books white-theme screenshots.
// Values live in design_tokens.dart; indices/order are persisted data.
const _whitePaper = LeafPrimitiveColors.paperWhite;
const _whiteFolioInk = LeafPrimitiveColors.whiteFolioInk;

const papers = LeafPrimitiveColors.papers;
// The indices are stored data: yellow, green, blue, pink, purple.
const inks = LeafHighlightTokens.inks;
const inkLabels = ['金黄', '浅绿', '雾蓝', '柔粉', '浅紫'];
const lightMarker = LeafHighlightTokens.lightMarkers;
const _paletteDots = LeafHighlightTokens.paletteDots;
const _selectionBlue = LeafPrimitiveColors.selectionBlue;
const _selectionWash = LeafPrimitiveColors.selectionWash;
const readerUnderline = LeafHighlightTokens.underline;

int _readerPaperIndex(
  RowData style, [
  Brightness brightness = Brightness.light,
]) {
  final p = style['paper'];
  return p is int && p >= 0 && p < papers.length
      ? p
      : brightness == Brightness.dark
      ? 4
      : 0;
}

Color _readerPaper(RowData style, [Brightness brightness = Brightness.light]) =>
    papers[_readerPaperIndex(style, brightness)];

Color bookReaderInk(Color paper) =>
    LeafReaderSemanticTokens.bodyInkFor(paper);

const _typographyKeys = [
  'size',
  'height',
  'word',
  'letter',
  'margin',
  'sans',
  'font',
  'indent',
  'bold',
];

Color markerOn(int n, Color paper) =>
    LeafReaderSemanticTokens.highlightMarkerFor(n, paper);

/// Paint only: native line boxes may overlap by a fraction of a logical
/// pixel. Keep a narrow paper-coloured seam between consecutive markers.
/// Leave hit-testing, selection handles, glyph metrics and pagination intact.
RRect readerHighlightShape(Rect rect) {
  final inset = min(
    LeafHighlightTokens.insetMax,
    rect.height * LeafHighlightTokens.insetRatio,
  );
  return RRect.fromRectAndRadius(
    Rect.fromLTRB(rect.left, rect.top + inset, rect.right, rect.bottom - inset),
    const Radius.circular(LeafHighlightTokens.radius),
  );
}


class Reader extends StatefulWidget {
  final String id;
  final Book b;
  final int? startAt;
  final bool previewOnly;
  final ReaderChromeController? sharedChrome;
  final VoidCallback? onChromeChange;
  final int previewInitialOffset;
  final String? previewSectionPath;
  final ValueChanged<int>? onPreviewAnchor;
  final VoidCallback? onPreviewClose, onPageReady, onPreviewRenderError;
  final Future<ui.Image> Function(ui.Picture, int, int)? rasterizeTurnPage;
  const Reader(
    this.id,
    this.b, {
    super.key,
    this.startAt,
    this.previewOnly = false,
    this.sharedChrome,
    this.onChromeChange,
    this.previewInitialOffset = 0,
    this.previewSectionPath,
    this.onPreviewAnchor,
    this.onPreviewClose,
    this.onPreviewRenderError,
    this.onPageReady,
    this.rasterizeTurnPage,
  });
  @override
  State<Reader> createState() => _Reader();
}

class _Reader extends State<Reader>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  Book get b => widget.b;
  var useInitialPosition = true;
  // A note lookup is a temporary reading position, not a new bookmark.
  int? _annotationPeek;
  int get _visibleOffset => _annotationPeek ?? (m['pos'] as int? ?? 0);
  late final RowData _previewRecord = {
    'title': b.title,
    'pos': widget.previewInitialOffset,
    'length': b.length,
    'marks': <RowData>[],
  };
  RowData get m => widget.previewOnly ? _previewRecord : books[widget.id];
  List get marks => m['marks'];
  List? _indexedMarks;
  AnnotationIndex? _annotationIndex;
  AnnotationIndex get _marksForPage {
    final rows = marks;
    if (!identical(rows, _indexedMarks)) {
      _indexedMarks = rows;
      _annotationIndex = AnnotationIndex(rows);
    }
    return _annotationIndex!;
  }

  Layout? layout;
  Size? measured;
  ScrollController? _continuous;
  int? _selectionPage;
  Timer? _selectionCurlTimer;
  RangeDrag? _selectionCurlOwner;
  Offset? _selectionCurlFinger;
  int _selectionCurlDirection = 0;
  bool _selectionCrossedLeaf = false;

  int? _zoomPage;
  Timer? _selectionEdgeTimer;
  Offset? _selectionPointer;
  Offset _selectionGrab = Offset.zero;

  bool _scrollFillRunning = false, _scrollFillAgain = false;

  late final anim = AnimationController(vsync: this);
  ui.FragmentShader? shader;
  late final Future<void> _shaderReady;
  final cache = <int, ui.Image>{};
  final displayLists = <int, ui.Picture>{};
  final _bodyPictures = <int, ui.Picture>{};
  final _pictureFolios = Expando<String>();

  @visibleForTesting
  String? get debugPaintedFolio {
    final paper = displayLists[page];
    return paper == null ? null : _pictureFolios[paper];
  }

  ui.Picture? heldDisplayList;
  int page = 0, dir = 1, epoch = 0;
  late final chrome =
      widget.sharedChrome ?? ReaderChromeController(widget.previewOnly);
  bool get tools => chrome.visible;
  set tools(bool value) => chrome.setVisible(value);
  bool loading = true, foreground = true, menu = false;
  bool exiting = false;
  String? error;
  double tilt = 0, delta = 0, dpr = 1;
  Motion phase = Motion.idle;
  int? a, z;
  dynamic selected;
  RangeDrag? rangeDrag;
  int? handlePointer;
  _AnnotationMenu annotationMenu = _AnnotationMenu.actions;
  _PdfSelection? _pdfSelection;
  (int, Offset)? _pdfStart;
  Offset? _pdfEnd;
  int _pdfSelectionTicket = 0;
  bool savingMark = false;
  ui.Image? pendingMarkImage;

  Timer? ticker;
  Session? session;
  final watch = Stopwatch();
  final key = GlobalKey();
  final _bookmarkPullKey = GlobalKey<_BookmarkPullViewState>();
  final _bookmarkPreview = ValueNotifier<_BookmarkPreview?>(null);
  late final Listenable _turnPaintListenable = Listenable.merge([
    anim,
    _bookmarkPreview,
  ]);
  bool _returning = false;
  final sourceStack = <int>[];
  final rendering = <(int, int), Future<void>>{};
  final _textures = <(int, int, _BookmarkTextureState), _RasterJob>{};
  final _rasterQueue = <_RasterJob>[];
  bool _rasterRunning = false;
  final _textureBookmarks = Expando<_BookmarkTextureState>();
  Timer? _prefetchTimer;
  int _request = 0;
  bool? _releasedTurn;
  bool _gesturePreparing = false;
  bool _turnTextures = false;
  final resourceCache = <String, Uint8List>{};
  final _resourceReads = <String, Future<Uint8List?>>{};
  int resourceBytes = 0;

  Brightness _appearanceBrightness = Brightness.light;
  Color? _paperTransitionFrom;
  bool _paperPaintBusy = false, _paperQueued = false;
  final _paintedPaper = ValueNotifier<Color?>(null);
  final _paperGhosts = <int, ui.Picture>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Subscribe to the platform aspect directly, even if a route's inherited
    // CupertinoTheme object is reused when only Android uiMode changes.
    final platform = MediaQuery.platformBrightnessOf(context);
    _appearanceBrightness = CupertinoTheme.of(context).brightness ?? platform;
    _queuePaperRefresh();
  }

  @override
  void didChangePlatformBrightness() {
    _queuePaperRefresh(readPlatform: true);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !exiting && widget.sharedChrome == null) chrome.sync();
    });
    _shaderReady = ui.FragmentProgram.fromAsset('shaders/turn.frag')
        .then((p) {
          if (mounted && !exiting) setState(() => shader = p.fragmentShader());
        })
        .catchError((_) {});
    ticker = Timer.periodic(const Duration(seconds: 12), (_) => tick());
  }

  late final _sessionNonce = Random.secure().nextInt(1 << 32).toRadixString(16);
  int _sessionSequence = 0;

  void _setState(VoidCallback fn) => setState(fn);

  @override
  void didHaveMemoryPressure() {
    releaseGlobalReadCaches();
    layout?.discardMeasuredPainters();
    _folioCursor?.discardMeasuredPainters();
    _prefetchTimer?.cancel();
    warmTimer?.cancel();
    // Preserve the currently drawn page and pinned curl textures.
    if (idle && !_scrollMode && a == null && layout != null) {
      _pruneFrames(layout!, low: page, high: page);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (exiting) return;
    final wasForeground = foreground;
    foreground = state == AppLifecycleState.resumed;
    if (foreground) chrome.sync();
    if (!foreground) {
      if (wasForeground) {
        tick(end: true);
        warmTimer?.cancel();
        if (state != AppLifecycleState.paused) readingStateWriter.expedite();
        reset();
      }
      if (state == AppLifecycleState.paused && readingStateWriter.pending) {
        persist();
      }
    } else {
      _queuePaperRefresh(readPlatform: true);
      begin();
      if (layout != null) {
        warm(layout!);
        if (!loading) _scheduleFrames(layout!, page, epoch);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _beginExit();
    _paintedPaper.dispose();
    _folioChanges.dispose();
    _bookmarkPreview.dispose();
    _folioCursor?.discardMeasuredPainters();
    _continuous?.removeListener(_scrollMoved);
    _continuous?.dispose();
    _continuous = null;
    final images = [
      ...cache.values,
      if (pendingMarkImage != null) pendingMarkImage!,
    ];
    final pictures = [
      ...displayLists.values,
      ..._bodyPictures.values,
      ..._paperGhosts.values,
      if (heldDisplayList != null) heldDisplayList!,
    ];
    final oldShader = shader;
    for (final i in displayLists.keys) {
      layout?.free(i);
    }
    cache.clear();
    displayLists.clear();
    _bodyPictures.clear();
    _paperGhosts.clear();
    if (layout != null) {
      if (widget.previewOnly) {
        layout!.discardMeasuredPainters();
      } else {
        parkReaderLayout(layout!);
      }
    }
    anim.dispose();
    resourceCache.clear();
    resourceBytes = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      trace.Timeline.timeSync('Lanjian.reader.release-artifacts', () {
        for (final pic in pictures) {
          pic.dispose();
        }
        for (final image in images) {
          image.dispose();
        }
        oldShader?.dispose();
      });
    });
    WidgetsBinding.instance.ensureVisualUpdate();
    bridge.invokeMethod('light', -1.0);
    super.dispose();
  }

  EdgeInsets _turnPaperInsets = EdgeInsets.zero;

  Timer? warmTimer;
  Layout? warming, _activeFolioWork;
  final _folioChanges = ValueNotifier<int>(0);
  Layout? _folioCursor, _folioDisplay;
  String? _folioKey;
  List<int>? _diskFolios;
  bool _triedFolioCache = false, _folioPanel = false;
  int _checkpointScheduled = 0;
  String? _checkpointPath, _checkpointSource;
  String? _resolvedBookSource;
  int debugResumedFolioPages = 0;
  final _checkpointClock = Stopwatch()..start();
  Layout? _scheduledFolioLayout;

  List<dynamic>? _bookmarkIndexSource;
  List<(int, Map)> _bookmarkIndex = const [];
  (
    String?,
    String,
    String,
    double,
    double,
    TextScaler,
    TextDirection,
    String,
    ({double width, double height, double baseline}),
    double,
    double,
  )?
  _returnMetricsCache;

  @override
  Widget build(BuildContext context) {
    final l = layout;
    final visiblePaper = _paperTransitionFrom ?? l?.paper ?? _effectivePaper;
    final viewport = chrome.viewport(context);
    final paperInsets = widget.previewOnly
        ? EdgeInsets.zero
        : EdgeInsets.only(top: viewport.top, bottom: viewport.bottom);
    _turnPaperInsets = paperInsets;
    final ink = bookReaderInk(visiblePaper);
    return PopScope(
      canPop: a == null && _pdfSelection == null && _annotationPeek == null,
      onPopInvokedWithResult: (pop, _) {
        if (pop) {
          _beginExit();
          return;
        }
        if (a != null || _pdfSelection != null) {
          setState(clear);
        } else if (_annotationPeek != null) {
          returnToSource();
        }
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: _overlayFor(
          visiblePaper.computeLuminance() < .25,
          readerPaper: !widget.previewOnly,
        ),
        child: CupertinoPageScaffold(
          backgroundColor: visiblePaper,
          resizeToAvoidBottomInset: false,
          child: LayoutBuilder(
            builder: (c, box) {
              // Only the body is inset; paper is painted below it edge to
              // edge without moving the gesture or selection coordinates.
              final s = box.deflate(viewport).biggest;
              final ratio = MediaQuery.devicePixelRatioOf(c);
              if (measured != s || ratio != dpr) {
                measured = s;
                dpr = ratio;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && measured == s && dpr == ratio) {
                    final initial = useInitialPosition ? widget.startAt : null;
                    useInitialPosition = false;
                    reload(
                      reflow: true,
                      pos: initial,
                      peek: initial != null ? true : null,
                    );
                  }
                });
              }
              final visible =
                      displayLists.containsKey(page) ||
                      heldDisplayList != null ||
                      pendingMarkImage != null,
                  scroll = settings['mode'] == 2;
              final margin = l?.margin ?? 24.0;
              final bookmarkTint = _bookmarkBlue(visiblePaper);
              final bookmarkTop = _bookmarkTop;
              final bookmarkRight = _bookmarkBoxRight(s.width, margin);
              final pageReady =
                  (visible || (scroll && _continuous != null)) &&
                  !loading &&
                  error == null;
              final savedBookmark = pageReady && _onPageBookmarks().isNotEmpty;
              final drawable =
                  l != null &&
                  error == null &&
                  (visible || (scroll && _continuous != null && !loading));
              final String? returnLabel = _annotationPeek != null
                  ? '回到阅读处'
                  : sourceStack.isNotEmpty
                  ? '返回跳转前'
                  : null;
              final String returnShort = _annotationPeek != null
                  ? '回原处'
                  : '返回原处';
              final showReturn =
                  returnLabel != null &&
                  !loading &&
                  !menu &&
                  !exiting &&
                  foreground &&
                  phase == Motion.idle &&
                  !_paperPaintBusy &&
                  a == null &&
                  _pdfSelection == null;
              final toolbarShown =
                  !widget.previewOnly &&
                  tools &&
                  !loading &&
                  visible &&
                  a == null;
              final returnMargin = margin;
              final returnInk = l?.folioInk ?? bookReaderInk(visiblePaper);
              Widget? footerReturn, toolbarReturn;
              var footerHeight = 44.0;
              if (showReturn) {
                final scaler = MediaQuery.textScalerOf(c);
                final direction = Directionality.of(c);
                final String? folioLabel =
                    !widget.previewOnly && l != null && l.isSealed(page)
                    ? _pageFolio(l, page)
                    : null;
                final cached = _returnMetricsCache;
                final String display;
                final ({double width, double height, double baseline}) metrics;
                final double boxWidth;
                final double refBaseline;
                if (cached != null &&
                    cached.$1 == folioLabel &&
                    cached.$2 == returnLabel &&
                    cached.$3 == returnShort &&
                    cached.$4 == returnMargin &&
                    cached.$5 == s.width &&
                    cached.$6 == scaler &&
                    cached.$7 == direction) {
                  display = cached.$8;
                  metrics = cached.$9;
                  boxWidth = cached.$10;
                  refBaseline = cached.$11;
                } else {
                  final uiFont = appFontFamily(settings);
                  final uiFallback = appFontFallback(settings);
                  final returnStyle = TextStyle(
                    fontFamily: uiFont,
                    fontFamilyFallback: uiFallback,
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: returnInk,
                  );
                  final folioWidth = folioLabel == null
                      ? 0.0
                      : _measureReaderText(
                          c,
                          folioLabel,
                          TextStyle(
                            fontFamily: uiFont,
                            fontFamilyFallback: uiFallback,
                            fontSize: 12,
                          ),
                        ).width;
                  final referenceFolio = _measureReaderText(
                    c,
                    '0',
                    TextStyle(
                      fontFamily: uiFont,
                      fontFamilyFallback: uiFallback,
                      fontSize: 12,
                    ),
                  );
                  final available = folioLabel != null
                      ? max(
                          0.0,
                          s.width / 2 - returnMargin - folioWidth / 2 - 12,
                        )
                      : max(0.0, s.width - 2 * returnMargin);
                  final full = _measureReaderText(
                    c,
                    returnLabel,
                    returnStyle,
                    textScaler: scaler,
                  );
                  final short = _measureReaderText(
                    c,
                    returnShort,
                    returnStyle,
                    textScaler: scaler,
                  );
                  String nextDisplay = returnLabel;
                  var nextMetrics = full;
                  var nextBoxWidth = 0.0;
                  if (max(44.0, full.width) <= available) {
                    nextDisplay = returnLabel;
                  } else if (max(44.0, short.width) <= available) {
                    nextDisplay = returnShort;
                    nextMetrics = short;
                  } else {
                    nextDisplay = returnShort;
                    nextBoxWidth = max(44.0, available);
                    final scale = (nextBoxWidth / max(1.0, short.width)).clamp(
                      0.0,
                      1.0,
                    );
                    if (scale < 1) {
                      nextMetrics = (
                        width: short.width * scale,
                        height: short.height * scale,
                        baseline: short.baseline * scale,
                      );
                    }
                  }
                  display = nextDisplay;
                  metrics = nextMetrics;
                  boxWidth = nextBoxWidth;
                  refBaseline = referenceFolio.baseline;
                  _returnMetricsCache = (
                    folioLabel,
                    returnLabel,
                    returnShort,
                    returnMargin,
                    s.width,
                    scaler,
                    direction,
                    display,
                    metrics,
                    boxWidth,
                    refBaseline,
                  );
                }
                Widget buildReturn({required bool toolbar}) {
                  final height = toolbar
                      ? max(44.0, metrics.height)
                      : max(44.0, metrics.baseline - refBaseline + 30);
                  final pad = toolbar
                      ? max(0.0, (height - metrics.height) / 2)
                      : max(0.0, height - metrics.baseline - 30 + refBaseline);
                  if (!toolbar) footerHeight = height;
                  return _ReaderReturnText(
                    label: display,
                    semanticLabel: returnLabel,
                    ink: returnInk,
                    onPressed: _returning
                        ? null
                        : () => unawaited(returnToSource()),
                    height: height,
                    topPadding: pad,
                    boxWidth: boxWidth > 0 ? boxWidth : null,
                    textHeight: boxWidth > 0 ? metrics.height : null,
                  );
                }

                if (toolbarShown) {
                  toolbarReturn = buildReturn(toolbar: true);
                } else {
                  footerReturn = buildReturn(toolbar: false);
                }
              }
              Widget fadeInReturn(Widget child) =>
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: MediaQuery.disableAnimationsOf(c)
                        ? Duration.zero
                        : LeafMotion.floatEnter,
                    builder: (_, opacity, child) =>
                        Opacity(opacity: opacity, child: child),
                    child: child,
                  );
              return Stack(
                fit: StackFit.expand,
                children: [
                  if (l != null && drawable && (!scroll || _continuous == null))
                    Positioned.fill(
                      key: const ValueKey('reader-turn-paper'),
                      left: viewport.left,
                      right: viewport.right,
                      top: viewport.top - paperInsets.top,
                      bottom: viewport.bottom - paperInsets.bottom,
                      child: IgnorePointer(
                        child: RepaintBoundary(
                          child: AnimatedBuilder(
                            animation: _turnPaintListenable,
                            builder: (_, __) {
                              final image = _turnTextures
                                  ? cache[page]
                                  : pendingMarkImage;
                              final other = _turnTextures
                                  ? cache[page + dir]
                                  : null;
                              return CustomPaint(
                                painter: Turn(
                                  image,
                                  other,
                                  shader,
                                  anim.value,
                                  tilt,
                                  dir < 0,
                                  settings['mode'] == 1,
                                  visiblePaper,
                                  waiting:
                                      phase == Motion.preparing &&
                                      _gesturePreparing,
                                  flat: displayLists[page] ?? heldDisplayList,
                                  flatOther: displayLists[page + dir],
                                  rasterScaleX:
                                      (l.size.width * dpr).round() / s.width,
                                  rasterScaleY:
                                      (l.size.height * dpr).round() / s.height,
                                  paperInsets: paperInsets,
                                  currentBookmark: _onPageBookmarks(
                                    page,
                                    l,
                                  ).isNotEmpty,
                                  otherBookmark: _onPageBookmarks(
                                    page + dir,
                                    l,
                                  ).isNotEmpty,
                                  bookmarkTop: bookmarkTop,
                                  bookmarkMargin: margin,
                                  bookmarkPreview: _bookmarkPreview.value,
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: viewport,
                    child: Stack(
                      key: key,
                      children: [
                        if (l != null && drawable)
                          Positioned.fill(
                            child: RepaintBoundary(
                              child: _BookmarkPullView(
                                key: _bookmarkPullKey,
                                active: () => _canBookmark,
                                continuous: scroll,
                                position: () => _bookmarkOffset,
                                saved: () => _onPageBookmarks().isNotEmpty,
                                onToggle: _toggleBookmark,
                                tint: bookmarkTint,
                                ribbonTop: bookmarkTop,
                                ribbonRight: bookmarkRight,
                                preview: _bookmarkPreview,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTapUp: (d) => tap(d.localPosition),
                                  onLongPressStart: (d) =>
                                      select(d.localPosition, d.globalPosition),
                                  onLongPressMoveUpdate: (d) =>
                                      moveSelection(d.globalPosition),
                                  onLongPressEnd: (_) => endSelectionDrag(),
                                  onLongPressCancel: endSelectionDrag,
                                  onHorizontalDragUpdate: scroll
                                      ? null
                                      : (d) => drag(d.delta.dx, d.delta.dy),
                                  onHorizontalDragCancel: () =>
                                      _finishDrag(false),
                                  onHorizontalDragEnd: (d) {
                                    double v =
                                        -dir * d.velocity.pixelsPerSecond.dx;
                                    _finishDrag(
                                      v > 460 ||
                                          (v >= -460 && _turnProgress > .34),
                                    );
                                  },
                                  onDoubleTapDown: b.pdf == 0 || !scroll
                                      ? null
                                      : (d) {
                                          final (target, _) = _scrollHit(
                                            l,
                                            d.localPosition,
                                          );
                                          _zoomPage = l.isSealed(target)
                                              ? target
                                              : null;
                                        },
                                  onDoubleTap: b.pdf == 0
                                      ? null
                                      : () async {
                                          try {
                                            final target = scroll
                                                ? _zoomPage ?? page
                                                : page;
                                            final data = await bridge
                                                .invokeMethod<Uint8List>(
                                                  'pdf',
                                                  {
                                                    'id': widget.id,
                                                    'page': target,
                                                    'detail': true,
                                                  },
                                                );
                                            if (mounted && data != null)
                                              zoom(data, pdfPage: target);
                                          } on PlatformException catch (error) {
                                            if (context.mounted) {
                                              await message(
                                                context,
                                                error.message ?? '无法放大这页 PDF',
                                              );
                                            }
                                          }
                                        },
                                  child: scroll && _continuous != null
                                      ? Padding(
                                          padding: EdgeInsets.only(
                                            bottom: footerReturn != null
                                                ? footerHeight
                                                : 0,
                                          ),
                                          child: _scrollViewport(l, s),
                                        )
                                      : const SizedBox.expand(),
                                ),
                              ),
                            ),
                          ),
                        if (error != null)
                          Center(child: Text(error!))
                        else if (loading && !visible)
                          const Center(child: CupertinoActivityIndicator()),
                        if (l != null &&
                            (visible ||
                                (scroll && _continuous != null && !loading)))
                          ...selection(l),
                        if (l != null && _pdfSelection != null && !loading)
                          _pdfSelectionOverlay(l, visiblePaper),
                        if (tools || error != null)
                          Positioned(
                            left: 4,
                            top: 0,
                            child: icon(
                              CupertinoIcons.xmark,
                              '返回书库',
                              () {
                                trace.Timeline.instantSync(
                                  'Lanjian.reader.close-tap',
                                );
                                final close = widget.onPreviewClose;
                                if (widget.previewOnly && close != null) {
                                  close();
                                } else {
                                  Navigator.pop(context);
                                }
                              },
                              size: 20,
                              color: ink,
                              cue: Cue.navigate,
                              direction: Direction.back,
                            ),
                          ),
                        if (toolbarShown)
                          Positioned(
                            bottom: 0,
                            left: 0,
                            right: 0,
                            child: ColoredBox(
                              color: visiblePaper,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (toolbarReturn != null)
                                    Padding(
                                      key: const ValueKey(
                                        'reader-return-toolbar',
                                      ),
                                      padding: EdgeInsets.only(
                                        right: returnMargin,
                                      ),
                                      child: Align(
                                        alignment: Alignment.centerRight,
                                        child: fadeInReturn(toolbarReturn),
                                      ),
                                    ),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceAround,
                                    children: [
                                      if (b.pdf == 0)
                                        icon(
                                          CupertinoIcons.list_bullet,
                                          '目录',
                                          () => panel(0),
                                          color: ink,
                                          cue: null,
                                        ),
                                      if (b.pdf == 0)
                                        icon(
                                          CupertinoIcons.bookmark,
                                          '高亮与批注',
                                          () => panel(1),
                                          color: ink,
                                          cue: null,
                                        ),
                                      CupertinoButton(
                                        padding: EdgeInsets.zero,
                                        onPressed: () => panel(4),
                                        child: ValueListenableBuilder<int>(
                                          valueListenable: _folioChanges,
                                          builder: (_, __, ___) => label(
                                            _pageFolio(l!, page),
                                            color: visiblePaper == _whitePaper
                                                ? l.folioInk
                                                : ink,
                                          ),
                                        ),
                                      ),
                                      if (b.pdf == 0)
                                        icon(
                                          CupertinoIcons.search,
                                          '全文搜索',
                                          () => panel(2),
                                          color: ink,
                                          cue: null,
                                        ),
                                      icon(
                                        CupertinoIcons.textformat,
                                        '主题与设置',
                                        () => panel(3),
                                        color: ink,
                                        cue: null,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (footerReturn != null)
                          Positioned(
                            key: const ValueKey('reader-return-footer'),
                            right: returnMargin,
                            bottom: 0,
                            child: fadeInReturn(footerReturn),
                          ),
                        if (savedBookmark)
                          Positioned(
                            top: bookmarkTop,
                            right: bookmarkRight,
                            child: ValueListenableBuilder<_BookmarkPreview?>(
                              valueListenable: _bookmarkPreview,
                              builder: (_, preview, __) => _SavedBookmarkRibbon(
                                bookmarkTint,
                                paintGlyph:
                                    scroll &&
                                    _continuous != null &&
                                    preview == null,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

// Reopening the same book at the same display and text settings reuses
// lightweight pagination only. Native pictures/bitmaps remain route-local.
Layout? _parkedReaderLayout;
void parkReaderLayout(Layout l) {
  l.discardMeasuredPainters();
  if (l.book.pdf != 0 || l.windowed) return;
  // Large books are not retained in `_opened`, and any evicted book will be
  // decoded into a fresh Book instance on reopen so `identical(parked.book, b)`
  // cannot match. Never retain an un-reusable layout in memory.
  if (l.book.length > _maxCachedBookLength || !_isBookInOpenedCache(l.book)) {
    if (identical(_parkedReaderLayout, l)) _parkedReaderLayout = null;
    return;
  }
  _parkedReaderLayout = l;
}

Layout takeReaderLayout(Book b, Size size, RowData settings) {
  final parked = _parkedReaderLayout;
  if (parked != null &&
      identical(parked.book, b) &&
      parked.size == size &&
      const [
        'size',
        'height',
        'word',
        'letter',
        'margin',
        'sans',
        'font',
        'indent',
        'paper',
        'bold',
      ].every((key) => parked.style[key] == settings[key])) {
    _parkedReaderLayout = null;
    return parked;
  }
  return Layout(b, size, settings);
}
