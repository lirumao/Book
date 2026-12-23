part of 'main.dart';

List<(int, String)> _scanReaderText(
  (String, String) input, {
  HanSearchIndex? index,
}) {
  final (text, query) = input;
  int safeBoundary(int pos) {
    if (pos <= 0 || pos >= text.length) return pos;
    final unit = text.codeUnitAt(pos);
    return unit >= 0xdc00 && unit <= 0xdfff ? pos - 1 : pos;
  }

  final Iterable<(int, int)> hits =
      index != null && HanSearchIndex.supports(query)
      ? index.matches(text, query).map((start) => (start, start + query.length))
      : RegExp(
          RegExp.escape(query),
          caseSensitive: false,
        ).allMatches(text).take(200).map((hit) => (hit.start, hit.end));
  return [
    for (final (start, end) in hits)
      (
        start,
        text.substring(
          safeBoundary(max(0, start - 12)),
          max(end, safeBoundary(min(text.length, end + 34))),
        ),
      ),
  ];
}

typedef _SearchCache = (String, String, String, String);

void _readerSearchWorker((SendPort, String, String, _SearchCache?) input) {
  final (reply, text, query, cache) = input;
  HanSearchIndex? index;
  try {
    if (cache != null && _fileRevision(cache.$3, cache.$2) == cache.$4) {
      index = HanSearchIndex.decode(
        PerformanceCacheEnvelope.open(cache.$1, HanSearchIndex.maxBytes),
        text.length,
      );
    }
    // Do not make the first search wait for index construction.
    reply.send(_scanReaderText((text, query), index: index));
  } catch (_) {
    Isolate.exit(reply, false);
  }
  // The route keeps at most one worker. A new query or disposal can kill this
  // derivative-only build; an interrupted temp file is never authoritative.
  if (cache != null && index == null) {
    try {
      if (_fileRevision(cache.$3, cache.$2) == cache.$4) {
        final built = HanSearchIndex.build(text);
        if (built != null) {
          _storeCurrent(cache.$1, built.bytes, cache.$2, cache.$3, cache.$4);
        }
      }
    } catch (_) {
      // Cache is optional; original text search already returned.
    }
  }
  Isolate.exit(reply, null);
}

class _ReaderSearchResults extends StatefulWidget {
  const _ReaderSearchResults({
    required this.text,
    required this.id,
    required this.initialSearch,
    required this.pageLabel,
    required this.chapterLabel,
    required this.onOpen,
  });

  final String text, initialSearch, id;
  final String? Function(int) pageLabel;
  final String Function(int) chapterLabel;
  final ValueChanged<int> onOpen;

  @override
  State<_ReaderSearchResults> createState() => _ReaderSearchResultsState();
}

class _ReaderSearchResultsState extends State<_ReaderSearchResults> {
  Timer? _timer;
  Isolate? _worker;
  ReceivePort? _results;
  int _generation = 0;
  String _query = '';
  bool _busy = false, _error = false;
  List<(int, String)> _items = const [];

  @override
  void initState() {
    super.initState();
    _search(widget.initialSearch, debounce: false);
  }

  void _cancel() {
    _generation++;
    _timer?.cancel();
    _worker?.kill(priority: Isolate.immediate);
    _worker = null;
    _results?.close();
    _results = null;
  }

  void _search(String value, {bool debounce = true}) {
    final query = value.trim();
    if (query == _query) return;
    _cancel();
    final generation = _generation;
    setState(() {
      _query = query;
      _items = const [];
      _busy = query.isNotEmpty;
      _error = false;
    });
    if (query.isEmpty) return;
    _timer = Timer(Duration(milliseconds: debounce ? 150 : 0), () async {
      final results = ReceivePort();
      _results = results;
      void finish(Object? value) {
        if (!mounted || generation != _generation) return;
        if (value == null) {
          // A worker that has already replied may finish its optional index.
          _results?.close();
          _results = null;
          _worker = null;
          return;
        }
        setState(() {
          _items = value is List<(int, String)> ? value : const [];
          _error = value is! List<(int, String)>;
          _busy = false;
        });
        if (value is! List<(int, String)>) _cancel();
      }

      results.listen(finish);
      try {
        final record = books[widget.id];
        // Cache identity includes the content source and normalization model,
        // including legacy TXT encoding; local offsets cannot contaminate it.
        final key = jsonEncode([
          record?['type'],
          record?['txtEncoding'],
          epubLayoutModelRevision,
          epubSnapshotVersion,
          widget.text.length,
        ]);
        final path = _performancePath(widget.id, 'han-search-1', key);
        final rev = _sourceRevision(widget.id);
        final _SearchCache? cache = path == null || rev == null
            ? null
            : (path, widget.id, local(widget.id).path, rev);
        final worker = await Isolate.spawn(
          _readerSearchWorker,
          (results.sendPort, widget.text, query, cache),
          onError: results.sendPort,
          debugName: 'Lanjian reader search',
        );
        if (mounted && generation == _generation && _results == results) {
          _worker = worker;
        } else {
          worker.kill(priority: Isolate.immediate);
        }
      } catch (_) {
        finish(false);
      }
    });
  }

  @override
  void dispose() {
    _cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      _ReaderSearchField(
        initialSearch: widget.initialSearch,
        onChanged: _search,
      ),
      Expanded(
        child: _busy
            ? const Center(child: CupertinoActivityIndicator())
            : _items.isEmpty
            ? Center(
                child: label(
                  _error
                      ? '无法搜索，请重试'
                      : _query.isEmpty
                      ? '输入关键词'
                      : '暂无内容',
                ),
              )
            : ListView.builder(
                itemCount: _items.length,
                itemBuilder: (_, i) {
                  final (offset, text) = _items[i];
                  final page = widget.pageLabel(offset);
                  final chapter = widget.chapterLabel(offset);
                  return CupertinoListTile(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    title: Text(text, maxLines: 4),
                    subtitle: chapter.isEmpty ? null : label(chapter, size: 12),
                    trailing: page == null ? null : label(page),
                    onTap: () => widget.onOpen(offset),
                  );
                },
              ),
      ),
    ],
  );
}
