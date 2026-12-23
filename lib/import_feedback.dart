part of 'main.dart';

// The native picker returns only after staging. No total or byte updates are
// available here. Motion below signals activity, never a completion fraction.
enum _ImportPhase {
  waiting('等待文件'),
  reading('正在读取图书'),
  firstChapter('正在准备首章'),
  ready('已加入书库');

  const _ImportPhase(this.label);
  final String label;
}

class _ImportSignal extends ValueNotifier<_ImportPhase?> {
  _ImportSignal() : super(null);
  int _serial = 0;
  Timer? _dismiss;

  int begin(bool picking) {
    _dismiss?.cancel();
    final token = ++_serial;
    value = picking ? _ImportPhase.waiting : null;
    return token;
  }

  void phase(int token, _ImportPhase phase) {
    if (_serial == token) value = phase;
  }

  void clear(int token) {
    if (_serial == token) value = null;
  }

  void ready(int token) {
    if (_serial != token) return;
    value = _ImportPhase.ready;
    // Hold only the receipt. The underlying shelf is immediately interactive.
    _dismiss = Timer(const Duration(milliseconds: 1500), () => clear(token));
  }

  void finish(int token) {
    if (value != _ImportPhase.ready) clear(token);
  }

  @override
  void dispose() {
    _serial++;
    _dismiss?.cancel();
    super.dispose();
  }
}

Widget _importOverlay(_ImportPhase? phase, bool busy) {
  if (phase == null) {
    return busy
        ? const ColoredBox(
            color: Color(0x55888888),
            child: Center(child: CupertinoActivityIndicator(radius: 16)),
          )
        : const SizedBox.shrink();
  }
  return Stack(
    fit: StackFit.expand,
    children: [
      if (busy)
        const ModalBarrier(dismissible: false, color: Color(0x14808080)),
      Center(
        child: IgnorePointer(
          child: Semantics(
            liveRegion: true,
            label: phase.label,
            excludeSemantics: true,
            child: _ImportReceipt(phase),
          ),
        ),
      ),
    ],
  );
}

class _ImportReceipt extends StatefulWidget {
  const _ImportReceipt(this.phase);
  final _ImportPhase phase;
  @override
  State<_ImportReceipt> createState() => _ImportReceiptState();
}

class _ImportReceiptState extends State<_ImportReceipt>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(vsync: this);
  bool? _reduced;
  double _atHandoff = .5;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (_reduced != reduced) {
      _reduced = reduced;
      _sync(initial: true);
    }
  }

  @override
  void didUpdateWidget(_ImportReceipt old) {
    super.didUpdateWidget(old);
    if ((old.phase == _ImportPhase.ready) !=
        (widget.phase == _ImportPhase.ready)) {
      _sync();
    }
  }

  void _sync({bool initial = false}) {
    if (widget.phase == _ImportPhase.ready) {
      _atHandoff = _clock.value;
      _clock.stop();
      if (_reduced == true || initial) {
        _clock.value = 1;
      } else {
        _clock.duration = const Duration(milliseconds: 260);
        _clock.forward(from: 0);
      }
    } else if (_reduced == true) {
      _clock.stop();
      _clock.value = .25;
    } else {
      _clock.repeat(period: const Duration(milliseconds: 1150));
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ink = LeafColors.brand.resolveFrom(context);
    return Container(
      width: min(272.0, 88 + 6 * MediaQuery.textScalerOf(context).scale(14.5)),
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        color: LeafColors.surface.resolveFrom(context),
        borderRadius: BorderRadius.circular(LeafRadius.floating),
        border: Border.all(
          color: CupertinoColors.separator.resolveFrom(context),
          width: .5,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x12000000),
            blurRadius: 16,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CustomPaint(
            size: const Size(38, 24),
            painter: _ImportStroke(
              _clock,
              ink,
              widget.phase == _ImportPhase.ready,
              _atHandoff,
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              widget.phase.label,
              style: LeafTypography.action.copyWith(
                color: CupertinoColors.label.resolveFrom(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Original Flutter drawing inspired by the public notboring.dev/c/progress
// demonstration. One three-point stroke remains the object through handoff.
class _ImportStroke extends CustomPainter {
  _ImportStroke(this.clock, this.ink, this.done, this.handoff)
    : super(repaint: clock);
  final Animation<double> clock;
  final Color ink;
  final bool done;
  final double handoff;

  @override
  void paint(Canvas canvas, Size size) {
    final t = done ? Curves.easeOutCubic.transform(clock.value) : 0.0;
    final phase = done ? handoff : clock.value;
    final y = size.height / 2, x = size.width / 2;
    final offset = x + (x - 9) * sin(2 * pi * phase);
    final pen = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (t < 1) {
      pen.color = ink.withValues(alpha: .18 * (1 - t));
      canvas.drawLine(Offset(2, y), Offset(size.width - 2, y), pen);
    }
    final a = Offset.lerp(Offset(offset - 7, y), Offset(x - 7, y), t)!;
    final b = Offset.lerp(Offset(offset, y), Offset(x - 2, y + 5), t)!;
    final c = Offset.lerp(Offset(offset + 7, y), Offset(x + 8, y - 6), t)!;
    pen.color = ink;
    canvas.drawPath(
      Path()
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy)
        ..lineTo(c.dx, c.dy),
      pen,
    );
  }

  @override
  bool shouldRepaint(_ImportStroke old) =>
      old.ink != ink ||
      old.done != done ||
      old.handoff != handoff ||
      old.clock != clock;
}
