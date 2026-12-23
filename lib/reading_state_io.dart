import 'dart:async';
import 'dart:convert';
import 'dart:developer' as dev;
import 'dart:io';
import 'dart:isolate';

typedef Snapshot = Map<String, dynamic>;
typedef StageState = Future<void> Function(String path, Snapshot data);

/// Used by ordinary reading checkpoints. One active worker and at most one
/// pending generation. Explicit mutations still use their existing awaited
/// synchronous durability/rollback contract.
class ReadingStateWriter {
  ReadingStateWriter({
    required this.onResult,
    this.onDispatchMicros,
    StageState? stage,
  }) : stage = stage;

  final StageState? stage;
  final void Function(bool) onResult;
  final void Function(int)? onDispatchMicros;
  int _generation = 0, _barrier = 0, _activeGeneration = 0;
  bool _running = false;
  Timer? _timer;
  ({String destination, Snapshot Function() snapshot, int gen})? _queued;
  Completer<void>? _drain;

  bool get pending => _activeGeneration > _barrier || _queued != null;
  Future<void> get settled => _drain?.future ?? Future<void>.value();

  void request(String destination, Snapshot Function() snapshot) {
    _drain ??= Completer<void>();
    _queued = (
      destination: destination,
      snapshot: snapshot,
      gen: ++_generation,
    );
    if (!_running) _schedule(const Duration(milliseconds: 180));
  }

  /// Called when pop is committed. Schedule outside the recording/build stack.
  void expedite() {
    if (!_running && _queued != null) _schedule(Duration.zero);
  }

  /// Before synchronous CRUD/restore writes: a stale worker may still finish
  /// its own temp file, but must not publish it.
  void invalidate() {
    _barrier = ++_generation;
    _queued = null;
    _timer?.cancel();
    _timer = null;
    if (!_running) _finishDrain();
  }

  void _schedule(Duration delay) {
    _timer?.cancel();
    _timer = Timer(delay, _pump);
  }

  void _finishDrain() {
    final p = _drain;
    _drain = null;
    p?.complete();
  }

  Future<void> _pump() async {
    _timer = null;
    final request = _queued;
    if (_running || request == null) return;
    _queued = null;
    _running = true;
    final gen = _activeGeneration = request.gen;
    final temp = '${request.destination}.pending-$pid-$gen';
    final trace = dev.TimelineTask()..start('Lanjian.state.checkpoint');
    try {
      final clock = Stopwatch()..start();
      final diskWork = dev.Timeline.timeSync('Lanjian.state.dispatch', () {
        final snapshot = request.snapshot();
        final events = snapshot['events'];
        final custom = stage;
        if (custom != null) return custom(temp, snapshot);
        if (events is List && events.length > 384) {
          return _stageHistory(
            temp,
            snapshot,
            events,
            () => gen == _generation,
          );
        }
        return stageOffThread(temp, snapshot);
      });
      onDispatchMicros?.call(clock.elapsedMicroseconds);
      await diskWork;
      if (gen == _generation && gen > _barrier) {
        // Same-directory publication and version check are consecutive on the
        // main isolate. No worker or async rename can overtake a newer commit.
        dev.Timeline.timeSync('Lanjian.state.publish', () {
          File(temp).renameSync(request.destination);
        });
        if (gen == _generation) onResult(true);
      }
    } on _SupersededCheckpoint {
      // New progress superseded the unpublished chunked snapshot.
    } catch (_) {
      if (gen == _generation) onResult(false);
    } finally {
      unawaited(File(temp).delete().then<void>((_) {}, onError: (Object _) {}));
      trace.finish();
      _running = false;
      _activeGeneration = 0;
      if (_queued != null) {
        _schedule(Duration.zero);
      } else {
        _finishDrain();
      }
    }
  }

  /// Large reading histories are copied to the worker in small,
  /// acknowledged batches. A generation change discards the partial temp
  /// document rather than publishing a mix of acknowledgements.
  Future<void> _stageHistory(
    String path,
    Snapshot data,
    List<dynamic> events,
    bool Function() alive,
  ) async {
    final responses = ReceivePort();
    final inbox = StreamIterator<dynamic>(responses);
    Isolate? worker;
    try {
      worker = await Isolate.spawn(
        _chunkWorker,
        (path, responses.sendPort),
        onError: responses.sendPort,
        onExit: responses.sendPort,
        debugName: 'lanjian-state-chunked',
      );
      if (!await inbox.moveNext() || inbox.current is! SendPort) {
        throw const FileSystemException('Checkpoint worker failed to start');
      }
      final channel = inbox.current as SendPort;
      Future<void> send(Object message) async {
        if (!alive()) throw const _SupersededCheckpoint();
        final t = Stopwatch()..start();
        dev.Timeline.timeSync(
          'Lanjian.state.send-chunk',
          () => channel.send(message),
        );
        onDispatchMicros?.call(t.elapsedMicroseconds);
        if (!await inbox.moveNext() || inbox.current != true) {
          throw const FileSystemException('Checkpoint worker write failed');
        }
      }

      await send(Map<String, dynamic>.of(data)..remove('events'));
      final size = events.length;
      for (int i = 0; i < size; i += 192) {
        if (!alive()) throw const _SupersededCheckpoint();
        await send(events.sublist(i, i + 192 <= size ? i + 192 : size));
      }
      await send(false); // closes + fsyncs the canonical JSON temp file
    } finally {
      worker?.kill(priority: Isolate.immediate);
      await inbox.cancel();
      responses.close();
    }
  }

  static void _chunkWorker((String, SendPort) args) {
    final out = File(args.$1).openSync(mode: FileMode.write);
    final commands = ReceivePort();
    args.$2.send(commands.sendPort);
    var first = true;
    commands.listen((msg) {
      try {
        if (msg is Map) {
          final t = jsonEncode(msg);
          out.writeStringSync(t.substring(0, t.length - 1));
          if (msg.isNotEmpty) out.writeStringSync(',');
          out.writeStringSync('"events":[');
        } else if (msg is List) {
          final t = jsonEncode(msg);
          if (!first) out.writeStringSync(',');
          out.writeStringSync(t.substring(1, t.length - 1));
          first = false;
        } else {
          out.writeStringSync(']}');
          out.flushSync();
          out.closeSync();
          commands.close();
        }
        args.$2.send(true);
      } catch (_) {
        try {
          out.closeSync();
        } catch (_) {}
        args.$2.send(false);
        commands.close();
      }
    });
  }

  /// Marshals only the snapshot; JSON/UTF-8 encoding and fsync happen in the
  /// worker. Dart transfers the message at isolate spawn, not via shared maps.
  static Future<void> stageOffThread(String path, Snapshot data) {
    final args = (path, data);
    return Isolate.run(() => _stage(args), debugName: 'lanjian-state');
  }

  static void _stage((String, Snapshot) args) {
    final bytes = dev.Timeline.timeSync(
      'Lanjian.state.encode.worker',
      () => utf8.encode(jsonEncode(args.$2)),
    );
    dev.Timeline.timeSync(
      'Lanjian.state.flush.worker',
      () => File(args.$1).writeAsBytesSync(bytes, flush: true),
    );
  }
}

class _SupersededCheckpoint implements Exception {
  const _SupersededCheckpoint();
}
