/// Cached ordering/filter metadata. Cover widgets and progress still read
/// live row data, so returning from Reader doesn't rebuild the full catalog
/// query or retain detached widget instances.
class ShelfProjection {
  Object? _source;
  int? _revision;
  int? _sort;
  List<String> _all = const [];
  List<String> _groups = const [];
  List<String> _ordered = const [];
  Map<String, String> _search = const {};
  Map<String, String> _membership = const {};
  String? _query, _group;
  List<String> _matching = const [];

  ({List<String> ids, List<String> groups, List<String> shown}) resolve(
    Map books,
    int revision,
    int sort,
    String query,
    String group,
  ) {
    if (!identical(_source, books) || revision != _revision || sort != _sort) {
      _source = books;
      _revision = revision;
      _sort = sort;
      _query = null;
      _all = [
        for (final k in books.keys.cast<String>())
          if (books[k]['hidden'] != true) k,
      ];
      _membership = {
        for (final id in _all) id: books[id]['group'] as String? ?? '',
      };
      _groups = _membership.values.where((x) => x.isNotEmpty).toSet().toList();
      _search = {
        for (final id in _all)
          id: '${books[id]['title']} ${books[id]['author']}'.toLowerCase(),
      };
      _ordered = [..._all]
        ..sort(
          (x, y) => sort == 2
              ? (books[x]['title'] as String).compareTo(
                  books[y]['title'] as String,
                )
              : (books[y]['recent'] as int? ?? 0).compareTo(
                  books[x]['recent'] as int? ?? 0,
                ),
        );
    }
    final needle = query.toLowerCase();
    if (_query != needle || _group != group) {
      _query = needle;
      _group = group;
      _matching = needle.isEmpty && group.isEmpty
          ? _ordered
          : [
              for (final id in _ordered)
                if ((group.isEmpty || _membership[id] == group) &&
                    (needle.isEmpty || _search[id]!.contains(needle)))
                  id,
            ];
    }
    return (ids: _all, groups: _groups, shown: _matching);
  }
}
