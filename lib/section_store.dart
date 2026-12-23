import 'dart:async';
import 'dart:collection';

/// Disposable section cache. The caller supplies the immutable source revision
/// as part of K; a local section is never an authoritative whole-book anchor.
class SectionStore<K, V> {
  SectionStore({
    required this.weight,
    required this.cacheable,
    this.maxEntries = 4,
    this.maxWeight = 1000000,
    this.maxActive = 1,
    this.maxPending = 3,
  }) : assert(
         maxEntries > 0 && maxWeight > 0 && maxActive > 0 && maxPending > 0,
       );

  final int Function(V) weight;
  final bool Function(K) cacheable;
  final int maxEntries, maxWeight, maxActive, maxPending;
  final _cache = LinkedHashMap<K, (V, int)>();
  final _queued = LinkedHashMap<K, _SectionRequest<V>>();
  final _running = <K, _SectionRequest<V>>{};
  int _units = 0;

  int get cachedEntries => _cache.length;
  int get cachedWeight => _units;
  int get running => _running.length;
  int get pending => _queued.length;

  Future<V?> load(K key, Future<V?> Function() loader) {
    final hit = _cache.remove(key);
    if (hit != null) {
      _cache[key] = hit;
      return Future.value(hit.$1);
    }
    final active = _running[key];
    if (active != null) return active.result.future;
    final pending = _queued.remove(key);
    if (pending != null) {
      _queued[key] = pending; // Most recent target takes precedence.
      return pending.result.future;
    }
    final request = _SectionRequest(loader);
    if (_queued.length >= maxPending) {
      _queued.remove(_queued.keys.first)!.result.complete(null);
    }
    _queued[key] = request;
    _pump();
    return request.result.future;
  }

  void _pump() {
    while (_running.length < maxActive && _queued.isNotEmpty) {
      final key = _queued.keys.last;
      final request = _queued.remove(key)!;
      _running[key] = request;
      unawaited(_execute(key, request));
    }
  }

  Future<void> _execute(K key, _SectionRequest<V> request) async {
    try {
      final value = await request.loader();
      if (value != null && !request.invalidated && cacheable(key)) {
        final cost = weight(value);
        if (cost >= 0 && cost <= maxWeight) {
          while (_cache.isNotEmpty &&
              (_cache.length >= maxEntries || _units + cost > maxWeight)) {
            _units -= _cache.remove(_cache.keys.first)!.$2;
          }
          _cache[key] = (value, cost);
          _units += cost;
        }
      }
      request.result.complete(request.invalidated ? null : value);
    } catch (e, s) {
      request.result.completeError(e, s);
    } finally {
      _running.remove(key);
      _pump();
    }
  }

  /// Remove derivatives and cancel waiting work; an in-flight native call
  /// cannot be preempted here, but its result can no longer be published.
  void invalidate(bool Function(K) matches) {
    for (final key in _cache.keys.where(matches).toList()) {
      _units -= _cache.remove(key)!.$2;
    }
    for (final key in _queued.keys.where(matches).toList()) {
      _queued.remove(key)!.result.complete(null);
    }
    for (final key in _running.keys.where(matches)) {
      _running[key]!.invalidated = true;
    }
  }
}

class _SectionRequest<V> {
  _SectionRequest(this.loader);
  final Future<V?> Function() loader;
  final result = Completer<V?>();
  bool invalidated = false;
}
