part of '../main.dart';

class _ReadingModes extends StatelessWidget {
  const _ReadingModes({required this.selected, required this.onSelected});
  final int selected;
  final ValueChanged<int> onSelected;
  static const names = ['卷页', '快速渐变', '滚动'];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final font = MediaQuery.textScalerOf(context).scale(14);
      if (constraints.maxWidth / 3 >= font * 4.4 + LeafSpacing.md) {
        return CupertinoSlidingSegmentedControl<int>(
          groupValue: selected,
          children: {for (var i = 0; i < names.length; i++) i: Text(names[i])},
          onValueChanged: (i) {
            if (i != null) {
              leafSound.play(
                Cue.select,
                const SoundPlayOptions(emphasis: Emphasis.subtle),
              );
              leafHaptics.play(LeafHapticIntent.optionToggle);
              onSelected(i);
            }
          },
        );
      }
      return Column(
        children: [
          for (var i = 0; i < names.length; i++)
            Semantics(
              selected: i == selected,
              child: CupertinoButton(
                minimumSize: const Size.square(LeafSpacing.target),
                padding: const EdgeInsets.symmetric(vertical: LeafSpacing.xxs),
                onPressed: () {
                  leafSound.play(
                    Cue.select,
                    const SoundPlayOptions(emphasis: Emphasis.subtle),
                  );
                  leafHaptics.play(LeafHapticIntent.optionToggle);
                  onSelected(i);
                },
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        names[i],
                        style: TextStyle(
                          color: LeafColors.foreground.resolveFrom(context),
                        ),
                      ),
                    ),
                    if (i == selected)
                      const LeafIcon.fromData(
                        CupertinoIcons.check_mark,
                        tone: LeafIconTone.accent,
                      ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _ReadingPaperChoices extends StatelessWidget {
  const _ReadingPaperChoices({
    required this.selected,
    required this.onSelected,
  });

  static const _names = ['白色', '羊皮纸', '浅绿', '深灰', '夜间', '浅灰'];
  final int selected;
  final ValueChanged<int> onSelected;

  Widget _swatch(BuildContext context, int paper, bool active) {
    final outline = active
        ? LeafColors.brand.resolveFrom(context)
        : CupertinoColors.systemGrey3.resolveFrom(context);
    return Container(
      width: 38,
      height: 38,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: outline, width: active ? 2 : 1),
      ),
      child: SizedBox(
        width: 30,
        height: 30,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: papers[paper],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    runSpacing: 4,
    children: [
      Semantics(
        label: '自动纸色，跟随应用外观',
        selected: selected < 0,
        button: true,
        onTap: () => onSelected(-1),
        child: ExcludeSemantics(
          child: CupertinoButton(
            key: const ValueKey('reading-paper-auto'),
            padding: EdgeInsets.zero,
            minimumSize: const Size(44, 44),
            onPressed: () {
              leafSound.play(
                Cue.select,
                const SoundPlayOptions(emphasis: Emphasis.subtle),
              );
              leafHaptics.play(LeafHapticIntent.optionToggle);
              onSelected(-1);
            },
            child: Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected < 0
                      ? LeafColors.brand.resolveFrom(context)
                      : CupertinoColors.systemGrey3.resolveFrom(context),
                  width: selected < 0 ? 2 : 1,
                ),
              ),
              child: Text(
                '自动',
                maxLines: 1,
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: 12,
                  color: LeafColors.foreground.resolveFrom(context),
                ),
              ),
            ),
          ),
        ),
      ),
      for (var i = 0; i < papers.length; i++)
        Semantics(
          label: '${_names[i]}主题',
          selected: i == selected,
          button: true,
          onTap: () => onSelected(i),
          child: ExcludeSemantics(
            child: CupertinoButton(
              key: ValueKey('reading-paper-$i'),
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 44),
              onPressed: () {
                leafSound.play(
                  Cue.select,
                  const SoundPlayOptions(emphasis: Emphasis.subtle),
                );
                leafHaptics.play(LeafHapticIntent.optionToggle);
                onSelected(i);
              },
              child: _swatch(context, i, i == selected),
            ),
          ),
        ),
    ],
  );
}

class _ReadingSliderRow extends StatefulWidget {
  const _ReadingSliderRow({
    required this.title,
    required this.value,
    required this.display,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String title, display;
  final double value, min, max;
  final ValueChanged<double> onChanged;

  @override
  State<_ReadingSliderRow> createState() => _ReadingSliderRowState();
}

class _ReadingSliderRowState extends State<_ReadingSliderRow> {
  late int _tick = _tickOf(widget.value);

  static int _tickOf(double v) => (v * 100).round();

  @override
  void didUpdateWidget(covariant _ReadingSliderRow old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _tick = _tickOf(widget.value);
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.title;
    final display = widget.display;
    final value = widget.value;
    final min = widget.min;
    final max = widget.max;
    final onChanged = widget.onChanged;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final titleWidth = 62 * scale;
    final valueWidth = 54 * scale;
    final caption = ExcludeSemantics(child: Text(title));
    final number = ExcludeSemantics(
      child: Text(
        display,
        textAlign: TextAlign.end,
        style: TextStyle(
          color: CupertinoColors.secondaryLabel.resolveFrom(context),
          fontSize: 14,
          fontFeatures: LeafTypography.numbers,
        ),
      ),
    );
    final slider = Semantics(
      label: title,
      value: display,
      child: SizedBox(
        height: LeafSpacing.target,
        child: CupertinoSlider(
          key: ValueKey('reading-slider-$title'),
          value: value.clamp(min, max).toDouble(),
          min: min,
          max: max,
          onChanged: (v) {
            final tick = _tickOf(v);
            if (tick != _tick) {
              _tick = tick;
              leafHaptics.play(LeafHapticIntent.sliderTick);
            }
            onChanged(v);
          },
          onChangeEnd: (_) => leafSound.play(
            Cue.select,
            const SoundPlayOptions(emphasis: Emphasis.subtle),
          ),
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth - titleWidth - valueWidth >= 120) {
          return Row(
            children: [
              SizedBox(width: titleWidth, child: caption),
              Expanded(child: slider),
              SizedBox(width: valueWidth, child: number),
            ],
          );
        }
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: caption),
                  const SizedBox(width: 8),
                  Expanded(child: number),
                ],
              ),
              slider,
            ],
          ),
        );
      },
    );
  }
}

class _ScrollSlicePainter extends CustomPainter {
  const _ScrollSlicePainter(this.picture, this.inset, this.scaleX, this.scaleY);
  final ui.Picture picture;
  final double inset, scaleX, scaleY;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(0, -inset);
    canvas.scale(1 / scaleX, 1 / scaleY);
    canvas.drawPicture(picture);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ScrollSlicePainter old) =>
      old.picture != picture ||
      old.inset != inset ||
      old.scaleX != scaleX ||
      old.scaleY != scaleY;
}

class _RangeHandle extends CustomPainter {
  const _RangeHandle(this.x, this.leading, this.glyphHeight, this.ink);
  final double x, glyphHeight;
  final bool leading;
  final Color ink;
  @override
  void paint(Canvas canvas, Size size) {
    final mid = leading ? size.height : 0.0;
    final h = glyphHeight / 2;
    final tip = mid + (leading ? -1 : 1) * (h + 4.0);
    final tail = mid + (leading ? 1 : -1) * h;
    canvas.drawCircle(
      Offset(x, tip + 2),
      8.2,
      Paint()
        ..color = const Color(0x280d2747)
        ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 3.6),
    );
    final color = Paint()..color = ink;
    canvas.drawLine(
      Offset(x, tail),
      Offset(x, tip),
      color
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(Offset(x, tip), 8.2, color);
  }

  @override
  bool shouldRepaint(_RangeHandle old) =>
      old.x != x ||
      old.leading != leading ||
      old.glyphHeight != glyphHeight ||
      old.ink != ink;
}

