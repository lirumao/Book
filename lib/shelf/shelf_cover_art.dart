part of '../main.dart';

// Cover typography is independent of stored titles, search and annotations.
Widget coverType(String name, String author, double w, {bool dark = false}) {
  final parts = RegExp(
    r'^(.+?)((?:[（(][^()（）]+[）)]\s*)+)$',
  ).firstMatch(name.trim());
  final title = (parts?.group(1) ?? name).trim().replaceAll(
    RegExp(r'[；;]\s*'),
    '\n',
  );
  final edition = parts == null
      ? ''
      : RegExp(
          r'[（(]([^()（）]+)[）)]',
        ).allMatches(parts.group(2)!).map((m) => m.group(1)!).join('\n');
  final by = author.trim().replaceFirst(
    RegExp(r'(?<=[一-龥])\s*[(（][A-Za-zÀ-ž][^（）()]*[)）]$'),
    '',
  );
  final lines = title.split('\n');
  final count = lines.map((v) => v.characters.length).reduce(max);
  Widget fit(String text, double start, int limit, bool bold) {
    TextStyle style(double size) => TextStyle(
      fontFamily: 'serif',
      fontSize: w * size,
      fontWeight: bold ? FontWeight.w700 : FontWeight.normal,
      color: Color(
        dark
            ? (bold ? 0xfffaf7ee : 0xffefeae0)
            : (bold ? 0xff21211f : 0xff393a37),
      ),
      height: bold ? 1.21 : 1.32,
    );
    var size = start;
    final tp = TextPainter(textDirection: TextDirection.ltr, maxLines: limit);
    while (size > .057) {
      tp.text = TextSpan(text: text, style: style(size));
      tp.layout(maxWidth: w * .807);
      if (!tp.didExceedMaxLines) break;
      size -= .004;
    }
    tp.dispose();
    return Text(
      text,
      style: style(size),
      maxLines: limit,
      overflow: TextOverflow.ellipsis,
      textScaler: TextScaler.noScaling,
    );
  }

  final rows = lines.length > 1
      ? min(3, lines.length)
      : count <= 8
      ? 1
      : count <= 14
      ? 2
      : 3;
  final size = min(.15, .795 / (count / rows).ceil().clamp(1, 10));
  return Padding(
    padding: EdgeInsets.fromLTRB(w * .105, w * .122, w * .075, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        fit(title, lines.length > 1 ? .122 : size, rows, true),
        if (edition.isNotEmpty) ...[
          SizedBox(height: w * .024),
          fit(edition, .062, 2, false),
        ],
        if (by.isNotEmpty) ...[
          SizedBox(height: w * .052),
          fit(by, .069, 2, false),
        ],
      ],
    ),
  );
}

Widget cover(String id, {bool hero = true, int? preview}) {
  final m = books[id];
  final name = m['title'] as String;
  final artwork = preview != null && preview >= 0
      ? preview
      : _activeArtCover(id, m);
  final forcedArtwork =
      preview != null && preview >= 0 ||
      (preview == null && m['artCover'] is int);
  final customFile = _customCoverFile(id, m);
  final customFirst =
      preview == _customCover ||
      (preview == null && m['customCoverSelected'] == true);
  final artDark = _darkArt.contains(artwork);
  Widget art() => LayoutBuilder(
    builder: (c, size) {
      final dpr = MediaQuery.devicePixelRatioOf(c);
      return Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            'assets/$artwork.webp',
            frameBuilder: DockBackdrop.onImage,
            fit: BoxFit.cover,
            cacheWidth: artwork >= 6
                ? (size.maxWidth * dpr).ceil().clamp(64, 360)
                : 440,
          ),
          if (artwork >= 6)
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: artDark
                      ? const [Color(0x800c1014), Color(0x480c1014), Color(0)]
                      : const [Color(0xa8f8f2e6), Color(0x60f8f2e6), Color(0)],
                  stops: const [0, .38, .63],
                ),
              ),
            ),
          coverType(name, m['author'] ?? '', size.maxWidth, dark: artDark),
        ],
      );
    },
  );
  Widget fileCover(String file, Widget Function() fallback) => Image.file(
    local(file),
    frameBuilder: DockBackdrop.onImage,
    fit: BoxFit.cover,
    cacheWidth: 440,
    errorBuilder: (_, e, s) => fallback(),
  );
  Widget original(Widget Function() fallback) => m['hasOriginalCover'] == false
      ? fallback()
      : fileCover('$id.jpg', fallback);
  Widget custom(Widget Function() fallback) =>
      customFile == null ? fallback() : fileCover(customFile, fallback);
  Widget child = AspectRatio(
    aspectRatio: 2 / 3,
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(LeafShelfComponentTokens.coverRadius),
        boxShadow: const [
          BoxShadow(
            color: LeafShelfComponentTokens.coverShadow,
            blurRadius: LeafShelfComponentTokens.coverShadowBlur,
            offset: LeafShelfComponentTokens.coverShadowOffset,
          ),
          BoxShadow(
            color: LeafShelfComponentTokens.coverKeyShadow,
            blurRadius: LeafShelfComponentTokens.coverKeyShadowBlur,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(LeafShelfComponentTokens.coverRadius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (forcedArtwork)
              art()
            else if (customFirst)
              custom(() => original(art))
            else
              original(() => custom(art)),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Color(0x20000000),
                    Color(0x14ffffff),
                    Color(0x14000000),
                    Color(0x00000000),
                  ],
                  stops: [0, .02, .032, .055],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  return hero ? Hero(tag: id, child: child) : child;
}
