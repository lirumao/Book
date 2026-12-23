part of '../main.dart';

/// any single-finger travel. Thereafter both pointer arenas are reserved for
/// the bookmark pull, so a successful gesture cannot move the reading anchor.
class _BookmarkTwoFingerGesture extends OneSequenceGestureRecognizer {
  _BookmarkTwoFingerGesture()
    : super(supportedDevices: const {ui.PointerDeviceKind.touch});

  bool Function()? enabled;
  VoidCallback? onStart;
  ValueChanged<Offset>? onUpdate;
  ValueChanged<bool>? onEnd;
  final Map<int, Offset> _points = {};
  Offset? _start;
  bool _paired = false;

  @override
  String get debugDescription => 'two-finger bookmark pull';

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      enabled?.call() == true && super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    startTrackingPointer(event.pointer, event.transform);
    _points[event.pointer] = event.localPosition;
    if (_points.length == 2) {
      _paired = true;
      resolve(GestureDisposition.accepted);
      _start = _centroid;
      onStart?.call();
    } else if (_points.length > 2) {
      _finish(false);
    }
  }

  Offset get _centroid =>
      _points.values.fold<Offset>(Offset.zero, (a, p) => a + p) /
      _points.length.toDouble();

  void _finish(bool released) {
    final paired = _paired;
    _paired = false;
    _start = null;
    final ids = _points.keys.toList(growable: false);
    _points.clear();
    resolve(GestureDisposition.rejected);
    for (final id in ids) {
      stopTrackingPointer(id);
    }
    if (paired) onEnd?.call(released);
  }

  @override
  void rejectGesture(int pointer) {
    if (_points.containsKey(pointer)) _finish(false);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  void handleEvent(PointerEvent event) {
    final previous = _points[event.pointer];
    if (previous == null) return;
    if (event is PointerMoveEvent) {
      if (_paired && _start != null) {
        _points[event.pointer] = event.localPosition;
        onUpdate?.call(_centroid - _start!);
      } else if ((event.localPosition - previous).distance > 8) {
        _finish(false);
      }
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _finish(event is PointerUpEvent);
    }
  }
}

/// Owns a qualified downward gesture in Flutter's arena, rather than
/// observing the same stream alongside page turning and text selection.
class _BookmarkPageGesture extends OneSequenceGestureRecognizer {
  bool Function()? enabled;
  VoidCallback? onStart;
  ValueChanged<Offset>? onUpdate;
  ValueChanged<bool>? onEnd;
  int? _tracking;
  Offset _origin = Offset.zero;
  bool _claimed = false;
  bool _accepted = false;

  @override
  String get debugDescription => 'paged bookmark pull';

  @override
  bool isPointerAllowed(PointerDownEvent event) {
    if (_tracking != null) {
      _finish(false);
      return false;
    }
    return enabled?.call() == true &&
        event.buttons == kPrimaryButton &&
        super.isPointerAllowed(event);
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _tracking = event.pointer;
    _origin = event.position;
    startTrackingPointer(event.pointer, event.transform);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (_tracking != event.pointer) return;
    if (event is PointerMoveEvent) {
      if (enabled?.call() != true) {
        _finish(false);
        return;
      }
      final delta = event.position - _origin;
      if (!_claimed) {
        final dx = delta.dx.abs();
        if (delta.dy <= -BookmarkPullCurve.activation ||
            (dx >= 20 && dx > delta.dy.abs() * 1.3)) {
          _finish(false);
          return;
        }
        if (delta.dy < BookmarkPullCurve.activation || delta.dy <= dx) {
          return;
        }
        _claimed = true;
        resolve(GestureDisposition.accepted);
        if (_tracking == null) return;
        onStart?.call();
      }
      onUpdate?.call(delta);
    } else if (event is PointerUpEvent) {
      // Android can report a different final up coordinate. Only actual
      // movement can retract a qualified drag; lift just finalizes it.
      _finish(_accepted && _claimed);
    } else if (event is PointerCancelEvent) {
      _finish(false);
    }
  }

  void _finish(bool released) {
    final p = _tracking;
    if (p == null) return;
    final notify = _claimed;
    _tracking = null;
    _claimed = _accepted = false;
    resolve(GestureDisposition.rejected);
    stopTrackingPointer(p);
    if (notify) onEnd?.call(released);
  }

  @override
  void acceptGesture(int pointer) {
    if (pointer == _tracking) _accepted = true;
  }

  @override
  void rejectGesture(int pointer) {
    if (pointer == _tracking) _finish(false);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}
}

Color _bookmarkBlue(Color paper) =>
    LeafReaderSemanticTokens.bookmarkFor(paper);

const _bookmarkGlyphSize = LeafBookmarkTokens.glyphSize;
const double _bookmarkInkRight = LeafBookmarkTokens.inkRight;
const double _bookmarkHeaderTop = LeafBookmarkTokens.headerTop;

final Path _cachedBookmarkRibbonPath = Path()
  ..moveTo(6, 2)
  ..lineTo(16, 2)
  ..quadraticBezierTo(17, 2, 17, 3)
  ..lineTo(17, 24)
  ..lineTo(11, 20)
  ..lineTo(5, 24)
  ..lineTo(5, 3)
  ..quadraticBezierTo(5, 2, 6, 2)
  ..close();

Path _bookmarkRibbonPath() => _cachedBookmarkRibbonPath;

