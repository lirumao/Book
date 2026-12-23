part of 'main.dart';

class _PdfSearch extends StatefulWidget {
  const _PdfSearch(this.id, this.pages, this.open);
  final String id;
  final int pages;
  final ValueChanged<int> open;

  @override
  State<_PdfSearch> createState() => _PdfSearchState();
}

class _PdfSearchState extends State<_PdfSearch> {
  final _matches = <(int, int)>[];
  int _ticket = 0, _checked = 0;
  bool _working = false, _searched = false;
  String? _error;
  Timer? _debounce;

  @override
  void dispose() {
    _ticket++;
    _debounce?.cancel();
    super.dispose();
  }

  void _change(String raw) {
    _debounce?.cancel();
    final ticket = ++_ticket;
    final query = raw.trim();
    setState(() {
      _matches.clear();
      _checked = 0;
      _error = null;
      _working = query.isNotEmpty;
      _searched = query.isNotEmpty;
    });
    if (query.isNotEmpty) {
      _debounce = Timer(
        const Duration(milliseconds: 250),
        () => unawaited(_run(query.characters.take(128).toString(), ticket)),
      );
    }
  }

  Future<void> _run(String query, int ticket) async {
    bool valid() => mounted && _ticket == ticket;
    try {
      for (var start = 0; valid() && start < widget.pages;) {
        final result = await bridge.invokeMapMethod<String, dynamic>(
          'pdfSearchChunk',
          {'id': widget.id, 'start': start, 'query': query},
        );
        if (!valid()) return;
        final next = result?['next'];
        final hits = result?['hits'];
        if (next is! int ||
            next <= start ||
            next > widget.pages ||
            hits is! List) {
          throw const FormatException('PDF 搜索结果无效');
        }
        final first = start;
        start = next;
        setState(() {
          _checked = next;
          for (final hit in hits) {
            if (hit is! List || hit.length != 2) continue;
            final page = hit[0], count = hit[1];
            if (page is int &&
                page >= first &&
                page < next &&
                count is int &&
                count > 0) {
              _matches.add((page, count));
            }
          }
        });
        // Short native requests yield to PDF rendering and can be cancelled
        // between batches without publishing an obsolete query.
        await Future<void>.delayed(const Duration(milliseconds: 12));
      }
    } on PlatformException catch (e) {
      if (valid()) setState(() => _error = e.message ?? '无法搜索这份 PDF');
    } on MissingPluginException {
      if (valid()) setState(() => _error = '这台设备未提供 PDF 文本搜索');
    } on FormatException {
      if (valid()) setState(() => _error = '无法搜索这份 PDF');
    } finally {
      if (valid()) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      CupertinoSearchTextField(placeholder: '搜索 PDF 文字', onChanged: _change),
      const SizedBox(height: 12),
      if (_error != null)
        Align(alignment: AlignmentDirectional.centerStart, child: Text(_error!))
      else if (_working)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text('已检查 $_checked / ${widget.pages} 页'),
        )
      else if (_searched && _matches.isEmpty)
        const Text('没有找到文本。图片扫描件没有可搜索的文字层。'),
      Expanded(
        child: ListView.builder(
          itemCount: _matches.length,
          itemBuilder: (_, i) {
            final (page, count) = _matches[i];
            return CupertinoListTile(
              title: Text('第 ${page + 1} 页'),
              trailing: Text('$count 处'),
              onTap: () => widget.open(page),
            );
          },
        ),
      ),
    ],
  );
}
