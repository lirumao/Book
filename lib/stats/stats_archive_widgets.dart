part of '../main.dart';

// ---------------------------------------------------------------------------

class _ArchiveBack extends StatelessWidget {
  const _ArchiveBack({required this.onBack, this.onMore});
  final VoidCallback? onBack, onMore;

  @override
  Widget build(BuildContext c) => SizedBox(
    height: 48,
    width: double.infinity,
    child: Stack(
      alignment: Alignment.center,
      children: [
        if (onBack != null)
          Positioned(
            left: 4,
            top: 0,
            bottom: 0,
            child: Center(
              child: Semantics(
                button: true,
                label: '返回',
                child: CupertinoButton(
                  key: const ValueKey('stats-archive-back'),
                  padding: EdgeInsets.zero,
                  minimumSize: const Size.square(48),
                  pressedOpacity: LeafMotion.pressOpacity,
                  onPressed: onBack,
                  child: Icon(
                    CupertinoIcons.chevron_left,
                    size: 26,
                    color: _archiveAccentOf(c),
                  ),
                ),
              ),
            ),
          ),
        if (onMore != null)
          Positioned(
            right: 4,
            top: 0,
            bottom: 0,
            child: Center(
              child: Semantics(
                button: true,
                label: '更多操作',
                child: CupertinoButton(
                  key: const ValueKey('stats-archive-more'),
                  padding: EdgeInsets.zero,
                  minimumSize: const Size.square(48),
                  pressedOpacity: LeafMotion.pressOpacity,
                  onPressed: onMore,
                  child: Icon(
                    CupertinoIcons.ellipsis,
                    size: 22,
                    color: _archiveAccentOf(c),
                  ),
                ),
              ),
            ),
          ),
        Semantics(
          header: true,
          child: Text(
            '阅读档案',
            key: const ValueKey('stats-archive-title'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _archivePrimaryText.resolveFrom(c),
              fontSize: 17,
              fontWeight: FontWeight.w600,
              height: 1.25,
            ),
          ),
        ),
      ],
    ),
  );
}

class _ArchivePeriodControl extends StatelessWidget {
  const _ArchivePeriodControl({required this.period, required this.onChanged});
  final int period;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext c) {
    final reduce = MediaQuery.disableAnimationsOf(c);
    final accent = _archiveAccentOf(c);
    final secondary = _archiveSecondaryText.resolveFrom(c);
    Widget tab(int i, String label) {
      final active = period == i;
      return Semantics(
        key: ValueKey('stats-archive-period-$i'),
        button: true,
        selected: active,
        label: label,
        child: ExcludeSemantics(
          child: CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            minimumSize: const Size(44, 44),
            pressedOpacity: LeafMotion.pressOpacity,
            onPressed: () {
              if (active) return;
              if (!reduce) leafHaptics.play(LeafHapticIntent.optionToggle);
              onChanged(i);
            },
            child: AnimatedDefaultTextStyle(
              duration: reduce
                  ? Duration.zero
                  : const Duration(milliseconds: 150),
              curve: Curves.easeOut,
              style: TextStyle(
                fontFamily: DefaultTextStyle.of(c).style.fontFamily,
                color: active ? accent : secondary,
                fontSize: 13,
                height: 1.2,
                fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                fontFeatures: LeafTypography.numbers,
              ),
              child: Text(label, maxLines: 1, softWrap: false),
            ),
          ),
        ),
      );
    }

    return Wrap(
      key: const ValueKey('stats-archive-scope-row'),
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 0,
      children: [
        SizedBox(
          height: 44,
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: 1,
            child: Text(
              '阅读时长',
              key: const ValueKey('stats-archive-duration-label'),
              style: TextStyle(
                color: secondary,
                fontSize: 13,
                height: 1.3,
                fontWeight: FontWeight.w400,
                fontFeatures: LeafTypography.numbers,
              ),
            ),
          ),
        ),
        Wrap(
          key: const ValueKey('stats-periods'),
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final (i, label) in const [
              (0, '日'),
              (1, '周'),
              (2, '月'),
              (3, '年'),
              (4, '全部'),
            ])
              tab(i, label),
          ],
        ),
      ],
    );
  }
}

class _ArchiveBookHeader extends StatelessWidget {
  const _ArchiveBookHeader({required this.id, required this.scope});
  final String id;
  final ReadingScope scope;

  @override
  Widget build(BuildContext c) {
    final exists = _statsBookHasMeta(id);
    final title = _statsBookDisplayTitle(id);
    final author = _statsBookAuthor(id);
    final first = scope.earliestKey;
    final start = first == null ? null : DateTime.tryParse(first);
    final startText = start == null
        ? '尚无阅读记录'
        : '${_archiveDotDate(start)} 首次阅读';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(width: 64, child: _statsBookCover(c, id)),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                key: const ValueKey('stats-archive-book-title'),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: exists
                      ? _archivePrimaryText.resolveFrom(c)
                      : _archiveSecondaryText.resolveFrom(c),
                  fontSize: 24,
                  height: 1.25,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (author.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  author,
                  key: const ValueKey('stats-archive-book-author'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _archiveDateText.resolveFrom(c),
                    fontSize: 14,
                    height: 1.3,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Text(
                startText,
                key: const ValueKey('stats-archive-book-start'),
                style: TextStyle(
                  color: _archiveSecondaryText.resolveFrom(c),
                  fontSize: 13,
                  height: 1.3,
                  fontWeight: FontWeight.w400,
                  fontFeatures: LeafTypography.numbers,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ArchiveDuration extends StatelessWidget {
  const _ArchiveDuration({required this.ms});
  final int ms;

  @override
  Widget build(BuildContext c) {
    final units = _archiveDurationUnits(ms);
    final primary = _archivePrimaryText.resolveFrom(c);
    final secondary = _archiveSecondaryText.resolveFrom(c);
    final numberStyle = TextStyle(
      color: primary,
      fontSize: 44,
      height: 1.0,
      fontWeight: FontWeight.w500,
      fontFeatures: LeafTypography.numbers,
    );
    final unitStyle = TextStyle(
      color: secondary,
      fontSize: 15,
      height: 1.0,
      fontWeight: FontWeight.w400,
      fontFeatures: LeafTypography.numbers,
    );
    return Semantics(
      key: const ValueKey('stats-archive-total'),
      container: true,
      liveRegion: true,
      label: '阅读时长，${_archiveDurationCompact(ms)}',
      child: ExcludeSemantics(
        child: Wrap(
          spacing: 12,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final (number, unit) in units)
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(number, maxLines: 1, style: numberStyle),
                  const SizedBox(width: 4),
                  Text(unit, maxLines: 1, style: unitStyle),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _ArchiveRecordRow extends StatelessWidget {
  const _ArchiveRecordRow({
    required this.label,
    required this.secondary,
    required this.duration,
    required this.semanticLabel,
    this.onTap,
  });
  final String label;
  final String? secondary;
  final String duration;
  final String semanticLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext c) {
    final accent = _archiveAccentOf(c);
    final secondaryColor = _archiveSecondaryText.resolveFrom(c);
    final primary = _archivePrimaryText.resolveFrom(c);
    final large = MediaQuery.textScalerOf(c).scale(13) > 19;
    final left = Wrap(
      spacing: 8,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          label,
          key: const ValueKey('stats-archive-record-label'),
          style: TextStyle(
            color: accent,
            fontSize: 13,
            height: 1.3,
            fontWeight: FontWeight.w500,
            fontFeatures: LeafTypography.numbers,
          ),
        ),
        if (secondary != null)
          Text(
            secondary!,
            key: const ValueKey('stats-archive-record-secondary'),
            style: TextStyle(
              color: secondaryColor,
              fontSize: 12,
              height: 1.3,
              fontWeight: FontWeight.w400,
              fontFeatures: LeafTypography.numbers,
            ),
          ),
      ],
    );
    final right = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          duration,
          key: const ValueKey('stats-archive-record-duration'),
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            color: primary,
            fontSize: 13,
            height: 1.3,
            fontWeight: FontWeight.w500,
            fontFeatures: LeafTypography.numbers,
          ),
        ),
        const SizedBox(width: 6),
        Icon(CupertinoIcons.chevron_right, size: 15, color: secondaryColor),
      ],
    );
    return Semantics(
      key: const ValueKey('stats-archive-record-row'),
      container: true,
      button: onTap != null,
      label: '$semanticLabel${onTap == null ? '' : '，查看记录'}',
      onTap: onTap,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: large
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: left,
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: right,
                        ),
                      ),
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: left),
                      const SizedBox(width: 8),
                      right,
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _ArchivePercentDisplay extends StatelessWidget {
  const _ArchivePercentDisplay({required this.value});
  final int value;

  @override
  Widget build(BuildContext c) {
    final primary = _archivePrimaryText.resolveFrom(c);
    final secondary = _archiveDateText.resolveFrom(c);
    final span = TextSpan(
      style: DefaultTextStyle.of(c).style,
      children: [
        TextSpan(
          text: '$value',
          style: TextStyle(
            color: primary,
            fontSize: 36,
            height: 1.0,
            fontWeight: FontWeight.w500,
            fontFeatures: LeafTypography.numbers,
          ),
        ),
        TextSpan(
          text: '%',
          style: TextStyle(
            color: secondary,
            fontSize: 16,
            height: 1.0,
            fontWeight: FontWeight.w400,
            fontFeatures: LeafTypography.numbers,
          ),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (c, box) {
        final painter = TextPainter(
          text: span,
          textScaler: MediaQuery.textScalerOf(c),
          textDirection: Directionality.of(c),
          maxLines: 1,
        )..layout();
        final overflows = painter.width > box.maxWidth;
        painter.dispose();
        final text = Text.rich(span, maxLines: 1, softWrap: false);
        if (!overflows) return text;
        return SizedBox(
          width: box.maxWidth,
          child: SingleChildScrollView(
            primary: false,
            scrollDirection: Axis.horizontal,
            child: text,
          ),
        );
      },
    );
  }
}

class _ArchiveProgressSection extends StatelessWidget {
  const _ArchiveProgressSection({required this.meta});
  final Map? meta;

  @override
  Widget build(BuildContext c) {
    final length = meta?['length'] is int ? meta!['length'] as int : 0;
    final pos = meta?['pos'] is int ? meta!['pos'] as int : null;
    final turns = meta?['turns'] is int ? meta!['turns'] as int : 0;
    final current = _archivePercent(pos, length);
    final secondary = _archiveSecondaryText.resolveFrom(c);
    final accent = _archiveAccentOf(c);
    return Row(
      key: const ValueKey('stats-archive-progress'),
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          flex: 1,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '当前阅读位置',
                style: TextStyle(
                  color: secondary,
                  fontSize: 12,
                  height: 1.35,
                  fontWeight: FontWeight.w400,
                ),
              ),
              const SizedBox(height: 8),
              Semantics(
                key: const ValueKey('stats-progress-current'),
                container: true,
                label: current.hasValue
                    ? '当前阅读位置，${current.value}%'
                    : '当前阅读位置，暂无数据',
                child: ExcludeSemantics(
                  child: current.hasValue
                      ? _ArchivePercentDisplay(value: current.value)
                      : Text(
                          '—',
                          style: TextStyle(
                            color: secondary,
                            fontSize: 36,
                            height: 1.0,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '累计翻页 $turns 次',
                key: const ValueKey('stats-progress-turns'),
                style: TextStyle(
                  color: secondary,
                  fontSize: 12,
                  height: 1.35,
                  fontWeight: FontWeight.w400,
                  fontFeatures: LeafTypography.numbers,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          flex: 1,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                container: true,
                label: current.hasValue
                    ? '当前位置百分位矩阵，${current.value}%'
                    : '当前位置百分位矩阵，暂无数据',
                child: ExcludeSemantics(
                  child: AspectRatio(
                    aspectRatio: 148 / 65,
                    child: CustomPaint(
                      key: const ValueKey('stats-progress-matrix'),
                      painter: _ArchiveProgressMatrixPainter(
                        progress: current.hasValue
                            ? current.fraction.clamp(0.0, 1.0).toDouble()
                            : 0.0,
                        activeColor: accent,
                        inactiveColor: _archiveProgressInactive.resolveFrom(c),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '0%',
                    style: TextStyle(
                      color: secondary,
                      fontSize: 11,
                      height: 1.2,
                      fontFeatures: LeafTypography.numbers,
                    ),
                  ),
                  Text(
                    '100%',
                    style: TextStyle(
                      color: secondary,
                      fontSize: 11,
                      height: 1.2,
                      fontFeatures: LeafTypography.numbers,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Archive body and adaptive matrices
