part of 'main.dart';

/// Keep a full page underneath a single high-resolution visible-region tile.
/// New work starts only after zoom/pan settles; the last tile never blanks it.
class _PdfZoomSurface extends StatefulWidget {
  const _PdfZoomSurface(this.data, this.id, this.page);
  final Uint8List data;
  final String id;
  final int page;

  @override
  State<_PdfZoomSurface> createState() => _PdfZoomSurfaceState();
}

class _PdfZoomSurfaceState extends State<_PdfZoomSurface> {
  final _transform = TransformationController();
  late final MemoryImage _preview = MemoryImage(widget.data);
  ImageStream? _stream;
  late final ImageStreamListener _listener;
  Size? _nativeSize;
  Size _extent = Size.zero;
  Timer? _settle;
  int _revision = 0;
  bool _inFlight = false, _settled = false, _unsupported = false;
  (Rect, MemoryImage)? _tile;

  @override
  void initState() {
    super.initState();
    _listener = ImageStreamListener((frame, _) {
      final size = Size(
        frame.image.width.toDouble(),
        frame.image.height.toDouble(),
      );
      frame.dispose();
      if (!mounted || size == _nativeSize) return;
      setState(() => _nativeSize = size);
    }, onError: (_, _) {});
    _stream = _preview.resolve(ImageConfiguration.empty)
      ..addListener(_listener);
    _transform.addListener(_changed);
  }

  @override
  void dispose() {
    _settle?.cancel();
    _stream?.removeListener(_listener);
    _transform.dispose();
    if (_tile case (_, final previous)) unawaited(previous.evict());
    unawaited(_preview.evict());
    super.dispose();
  }

  Rect? _pageRect(Size viewport) {
    final native = _nativeSize;
    if (native == null || viewport.isEmpty) return null;
    final scale = min(
      viewport.width / native.width,
      viewport.height / native.height,
    );
    return Alignment.center.inscribe(native * scale, Offset.zero & viewport);
  }

  void _changed() {
    _revision++;
    _settled = false;
    _settle?.cancel();
    if (_unsupported) return;
    _settle = Timer(const Duration(milliseconds: 170), () {
      _settled = true;
      unawaited(_request());
    });
  }

  Future<void> _request() async {
    if (!mounted || _unsupported || _inFlight || !_settled) return;
    final page = _pageRect(_extent);
    final zoom = _transform.value.getMaxScaleOnAxis();
    if (page == null || zoom < 1.65) return;
    final view = Rect.fromPoints(
      _transform.toScene(Offset.zero),
      _transform.toScene(Offset(_extent.width, _extent.height)),
    );
    final visible = page.intersect(view.inflate(24 / zoom));
    if (visible.isEmpty) return;
    final target = Rect.fromLTRB(
      (visible.left - page.left) / page.width,
      (visible.top - page.top) / page.height,
      (visible.right - page.left) / page.width,
      (visible.bottom - page.top) / page.height,
    );
    final old = _tile?.$1;
    if (old != null &&
        (target.center - old.center).distance < .004 &&
        (target.width - old.width).abs() < .006 &&
        (target.height - old.height).abs() < .006)
      return;
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final revision = _revision;
    _inFlight = true;
    try {
      final tile = await bridge.invokeMethod<Uint8List>('pdfTile', {
        'id': widget.id,
        'page': widget.page,
        'left': target.left.clamp(0.0, 1.0),
        'top': target.top.clamp(0.0, 1.0),
        'right': target.right.clamp(0.0, 1.0),
        'bottom': target.bottom.clamp(0.0, 1.0),
        'width': max(1, (visible.width * zoom * pixelRatio).round()),
        'height': max(1, (visible.height * zoom * pixelRatio).round()),
      });
      if (mounted && revision == _revision && tile != null && tile.isNotEmpty) {
        final oldImage = _tile?.$2;
        setState(() => _tile = (target, MemoryImage(tile)));
        if (oldImage != null) unawaited(oldImage.evict());
      }
    } on MissingPluginException {
      _unsupported = true;
    } on PlatformException {
      // Image still comes from the already rendered full page.
    } finally {
      _inFlight = false;
      if (mounted && revision != _revision && _settled) unawaited(_request());
    }
  }

  Widget _baseImage(BoxFit fit) => Image(
    image: _preview,
    fit: fit,
    errorBuilder: (_, _, _) => const Center(
      child: Text('无法显示此页 PDF', style: TextStyle(color: CupertinoColors.white)),
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      _extent = box.biggest;
      final page = _pageRect(_extent);
      final overlay = _tile;
      return InteractiveViewer(
        transformationController: _transform,
        maxScale: 6,
        child: SizedBox.expand(
          child: Stack(
            children: [
              if (page == null)
                Positioned.fill(child: _baseImage(BoxFit.contain))
              else
                Positioned.fromRect(rect: page, child: _baseImage(BoxFit.fill)),
              if (page != null && overlay != null)
                Positioned.fromRect(
                  rect: Rect.fromLTRB(
                    page.left + overlay.$1.left * page.width,
                    page.top + overlay.$1.top * page.height,
                    page.left + overlay.$1.right * page.width,
                    page.top + overlay.$1.bottom * page.height,
                  ),
                  child: Image(
                    image: overlay.$2,
                    fit: BoxFit.fill,
                    excludeFromSemantics: true,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
