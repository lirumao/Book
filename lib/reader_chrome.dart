part of 'main.dart';

class ReaderChromeController {
  ReaderChromeController(this.preview);
  final bool preview;

  bool visible = false;
  bool _closed = false;
  bool _keyboard = false;
  Timer? _restore;
  Size? _window;
  EdgeInsets _safe = EdgeInsets.zero;

  EdgeInsets viewport(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final safe = MediaQuery.paddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (_window != size) {
      _window = size;
      _safe = safe;
    }
    if (keyboard != _keyboard) {
      _keyboard = keyboard;
      _restore?.cancel();
      if (!keyboard && !preview && !_closed)
        _restore = Timer(const Duration(milliseconds: 1050), sync);
    }
    return _safe;
  }

  void setVisible(bool value) {
    if (visible == value) return;
    visible = value;
    sync();
  }

  Future<void> sync() async {
    if (preview || _closed || (_keyboard && !visible)) return;
    await _send(!visible);
  }

  Future<void> _send(bool hidden) async {
    try {
      await bridge.invokeMethod<void>('readerChrome', hidden);
    } on MissingPluginException {
      // Non-Android host.
    } on PlatformException catch (e) {
      debugPrint('Reader chrome: $e');
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _restore?.cancel();
    if (!preview) unawaited(_send(false));
  }
}
