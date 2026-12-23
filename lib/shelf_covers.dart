part of 'main.dart';

const _automaticCover = -1,
    _originalCover = -2,
    _customCover = -3,
    _pickCustomCover = -4,
    _artCoverCount = 42;
const _darkArt = {20, 21, 23, 24, 25, 30, 33, 34, 35, 38, 40};

int _activeArtCover(String id, RowData data) {
  final chosen = data['artCover'];
  return chosen is int && chosen >= 0 && chosen < _artCoverCount
      ? chosen
      : (int.tryParse(id.substring(0, min(id.length, 6)), radix: 16) ?? 0) %
            (data['coverCatalog'] == 1 ? _artCoverCount : 6);
}

String? _customCoverFile(String id, RowData data) {
  final hash = data['customCoverHash'];
  return hash is String && RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)
      ? '$id.custom-cover.$hash.png'
      : null;
}

Future<String?> _prepareCustomCover(String id) async {
  final bytes = await bridge.invokeMethod<Uint8List>('pickCover');
  if (bytes == null) return null;
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  try {
    final info = await ui.ImageDescriptor.encoded(buffer);
    try {
      if (info.width * info.height > 40 * 1000 * 1000) {
        throw const FormatException('图片像素过多，请选择较小的封面');
      }
      final scale = min(1.0, min(540 / info.width, 810 / info.height));
      final codec = await info.instantiateCodec(
        targetWidth: max(1, (info.width * scale).round()),
        targetHeight: max(1, (info.height * scale).round()),
      );
      try {
        final frame = await codec.getNextFrame();
        try {
          final png = await frame.image.toByteData(
            format: ui.ImageByteFormat.png,
          );
          if (png == null) throw const FormatException('无法处理这张图片');
          final result = png.buffer.asUint8List(
            png.offsetInBytes,
            png.lengthInBytes,
          );
          final hash = sha256.convert(result).toString();
          atomic(local('$id.custom-cover.$hash.png'), result);
          return hash;
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } finally {
      info.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

Future<int?> _chooseArtwork(
  BuildContext context,
  String id, {
  required bool hasOriginal,
}) {
  final data = books[id] as RowData;
  final savedArtwork = data['artCover'];
  final selected = data['customCoverSelected'] == true
      ? _customCover
      : data['original'] == true
      ? _originalCover
      : savedArtwork is int
      ? savedArtwork
      : _automaticCover;
  return _bookPanel<int>(
    context: context,
    builder: (sheet) => ClipRSuperellipse(
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(LeafRadius.sheet),
      ),
      child: ColoredBox(
        color: LeafColors.surface.resolveFrom(sheet),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: MediaQuery.sizeOf(sheet).height * .82,
            child: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    LeafSpacing.gutter,
                    8,
                    LeafSpacing.gutter,
                    8,
                  ),
                  sliver: SliverList.list(
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              '更换封面',
                              style: TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          CupertinoButton(
                            onPressed: () => Navigator.pop(sheet),
                            child: const Text('取消'),
                          ),
                        ],
                      ),
                      _coverPreference(
                        '自动选择',
                        selected == _automaticCover,
                        () => Navigator.pop(sheet, _automaticCover),
                      ),
                      if (hasOriginal)
                        _coverPreference(
                          '原封面',
                          selected == _originalCover,
                          () => Navigator.pop(sheet, _originalCover),
                        ),
                      if (_customCoverFile(id, data) != null)
                        _coverPreference(
                          '使用自定义封面',
                          selected == _customCover,
                          () => Navigator.pop(sheet, _customCover),
                        ),
                      _coverPreference(
                        '导入自定义封面',
                        false,
                        () => Navigator.pop(sheet, _pickCustomCover),
                      ),
                    ],
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 18),
                  sliver: SliverGrid.builder(
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 144,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                          childAspectRatio: 2 / 3,
                        ),
                    itemCount: _artCoverCount,
                    itemBuilder: (_, i) => Semantics(
                      selected: selected == i,
                      label: '艺术封面 ${i + 1}',
                      button: true,
                      onTap: () => Navigator.pop(sheet, i),
                      excludeSemantics: true,
                      child: CupertinoButton(
                        key: ValueKey('art-cover-$i'),
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.pop(sheet, i),
                        child: Stack(
                          children: [
                            cover(id, hero: false, preview: i),
                            if (selected == i)
                              const Positioned(
                                right: 6,
                                bottom: 6,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: CupertinoColors.white,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    CupertinoIcons.checkmark_alt_circle_fill,
                                    color: accent,
                                    size: 23,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Widget _coverPreference(String title, bool selected, VoidCallback choose) =>
    Semantics(
      selected: selected,
      child: CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 9),
        onPressed: choose,
        child: Row(
          children: [
            Expanded(child: Text(title)),
            if (selected) const Icon(CupertinoIcons.checkmark),
          ],
        ),
      ),
    );
