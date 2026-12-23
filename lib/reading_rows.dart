/// Returns usable measurements and the count omitted from the view. The
/// caller never writes this projection back to the archive. Conflicting IDs
/// are retained only in the source; an exact duplicate counts once.
({List<Map> rows, int questionable}) readingRows(Iterable records, Map books) {
  final accepted = <String, (Map, Object)>{};
  final conflicts = <String>{};
  var questionable = 0;
  for (final r in records) {
    if (r is! Map) {
      questionable++;
      continue;
    }
    final k = r['k'], id = r['id'], day = r['day'], hour = r['hour'];
    final days = day is String && day.length == 10
        ? DateTime.tryParse('${day}T00:00:00Z')
        : null;
    final t = r['t'], ms = r['ms'], a = r['a'], b = r['b'];
    if (k is! String ||
        k.isEmpty ||
        id is! String ||
        books[id] is! Map ||
        days == null ||
        days.toIso8601String().substring(0, 10) != day ||
        hour is! int ||
        hour < 0 ||
        hour > 23 ||
        t is! int ||
        t < 0 ||
        t > 253402300799999 ||
        ms is! int ||
        ms <= 0 ||
        ms > 7200000 ||
        a is! int ||
        b is! int ||
        a < 0 ||
        b < a ||
        b > 32000001 ||
        (r['tzOffsetMs'] != null &&
            (r['tzOffsetMs'] is! int ||
                (r['tzOffsetMs'] as int).abs() > 86400000))) {
      questionable++;
      continue;
    }
    if (conflicts.contains(k)) {
      questionable++;
      continue;
    }
    final signature = (id, day, hour, t, ms, a, b, r['tzOffsetMs'], r['visit']);
    final previous = accepted[k];
    if (previous == null) {
      accepted[k] = (r, signature);
    } else if (previous.$2 == signature) {
      questionable++;
    } else {
      questionable += 2;
      accepted.remove(k);
      conflicts.add(k);
    }
  }
  return (
    rows: accepted.values.map((e) => e.$1).toList(),
    questionable: questionable,
  );
}
