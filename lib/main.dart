import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:developer' as trace;
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data' show Float64List, Uint32List;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/physics.dart' show SpringDescription, SpringSimulation;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart'
    show
        GestureDisposition,
        OneSequenceGestureRecognizer,
        PointerCancelEvent,
        PointerDownEvent,
        PointerEvent,
        PointerMoveEvent,
        PointerUpEvent,
        kPrimaryButton;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:haptic_feedback/haptic_feedback.dart';
import 'package:vibration/vibration.dart';
import 'package:crypto/crypto.dart';

import 'design_tokens.dart';
import 'book_glass_tokens.dart';
import 'book_native_glass.dart';
import 'custom_font_validator.dart';
import 'dock.dart';
import 'dock_glass.dart';
import 'engine.dart';
import 'annotation_index.dart';
import 'annotation_anchor.dart';
import 'reading_state_io.dart';
import 'reading_rows.dart';
import 'reading_stats_projection.dart';
import 'section_store.dart';
import 'search_index.dart';
import 'shelf_projection.dart';
import 'sound/cuelume_synth.dart';
part 'reader/reading.dart';
part 'reader/reading_layout.dart';
part 'reader/reading_turn_painter.dart';
part 'reader/reading_sheet_widgets.dart';
part 'reader/reading_selection.dart';
part 'reader/reading_scroll.dart';
part 'reader/reading_render.dart';
part 'reader/reading_folio.dart';
part 'reader/reading_turn.dart';
part 'reader/reading_interactions.dart';
part 'reader/reading_lifecycle.dart';
part 'reader/reading_annotations_ctrl.dart';
part 'reader/reading_panel.dart';
part 'reader_chrome.dart';
part 'epub_first_open.dart';
part 'leaf_visual.dart';
part 'book_appearance.dart';
part 'reader_search.dart';
part 'reader_pdf_search.dart';
part 'reader_pdf_selection.dart';
part 'reader_pdf_tile.dart';
part 'reader_toc.dart';
part 'reader/bookmarks_model.dart';
part 'reader/bookmarks_gestures.dart';
part 'reader/bookmarks_painters.dart';
part 'reader/bookmarks_views.dart';
part 'txt_import.dart';
part 'reader_positions.dart';
part 'reader_font.dart';
part 'font_management_page.dart';
part 'shelf_covers.dart';
part 'import_feedback.dart';
part 'history_store.dart';
part 'stats/stats_view.dart';
part 'stats/stats_overview.dart';
part 'stats/stats_legacy_detail.dart';
part 'stats/stats_annual_print.dart';
part 'stats/stats_charts.dart';
part 'stats/stats_goals.dart';
part 'stats/stats_date_picker.dart';
part 'stats/stats_summary_calendar.dart';
part 'stats/stats_archive_tokens.dart';
part 'stats/stats_archive_widgets.dart';
part 'stats/stats_archive_body.dart';
part 'stats/stats_history_page.dart';
part 'stats/stats_history_filter.dart';
part 'stats/stats_day_page.dart';
part 'stats/stats_session_rank.dart';
part 'stats/stats_records_picker.dart';
part 'stats/stats_records_cards.dart';
part 'stats/stats_records_view.dart';
part 'shelf/shelf_notes_view.dart';
part 'shelf/shelf_quote_copy.dart';
part 'shelf/shelf_annotations_view.dart';
part 'inline_note.dart';
part 'annotation_glass.dart';
part 'selection_glass.dart';
part 'perf_cache.dart';
part 'layout_index.dart';
part 'shelf/app_shell.dart';
part 'shelf/book_decoder.dart';
part 'shelf/shelf_cover_art.dart';
part 'shelf/shelf_view.dart';
part 'shelf/shelf_backup.dart';
part 'shelf/shelf_import.dart';
part 'sound/leaf_sound.dart';
part 'haptics/leaf_haptics.dart';

const bookAppName = 'Book';

const bridge = MethodChannel('leaf'),
    accent = LeafColors.accent,
    gray = LeafColors.muted;
late String root;
RowData db = {
  'version': 1,
  'books': <String, dynamic>{},
  'events': [],
  'settings': <String, dynamic>{},
};
Map get books => db['books'];
List get events => db['events'];
RowData get settings => db['settings'];
final failure = ValueNotifier<String?>(null);
File local(String id) => File('$root/$id');
void atomic(File file, List<int> bytes) {
  final tmp = File('${file.path}.new');
  tmp.writeAsBytesSync(bytes, flush: true);
  tmp.renameSync(file.path);
}

int _catalogRevision = 0;
int _readingDataRevision = 0;
final readingStateWriter = ReadingStateWriter(
  onResult: (ok) => failure.value = ok ? _historyError : '无法保存，请检查剩余存储空间',
);
void queueProgress() =>
    readingStateWriter.request(local('state').path, () => db);

bool persist() {
  try {
    atomic(local('state'), utf8.encode(jsonEncode(db)));
    readingStateWriter.invalidate();
    _catalogRevision++;
    _readingDataRevision++;
    failure.value = _historyError;
    return true;
  } catch (_) {
    failure.value = '无法保存，请检查剩余存储空间';
    return false;
  }
}


const _asyncStateDecodeThresholdBytes = 96 * 1024;

Future<RowData?> _loadStateFile(File file) async {
  final stat = await file.stat();
  if (stat.type == FileSystemEntityType.notFound) return null;
  if (stat.type != FileSystemEntityType.file) {
    throw const FormatException();
  }
  final raw = await file.readAsString();
  final decoded = stat.size >= _asyncStateDecodeThresholdBytes
      ? await Isolate.run(() => jsonDecode(raw))
      : jsonDecode(raw);
  if (decoded is! Map<String, dynamic> ||
      decoded['version'] != 1 ||
      decoded['books'] is! Map ||
      decoded['events'] is! List) {
    throw const FormatException();
  }
  return decoded;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    // Launch independent native platform queries concurrently.
    final homeFuture = bridge.invokeMethod<String>('home');
    final perfFuture = bridge
        .invokeMapMethod<String, String>('performanceHome')
        .catchError((Object _) => null);
    final appearanceFuture = _readNativeAppearance();

    root = (await homeFuture)!;
    final loaded = await _loadStateFile(local('state'));
    if (loaded != null) db = loaded;
    await Future.wait<void>([
      _openHistory(),
      customFontStore.restoreOnStartup(),
    ]);

    final info = await perfFuture;
    perfCacheHome = info?['path'];
    perfTypographyRevision = info?['fonts'] ?? 'default';
    await appearanceFuture;

    leafSound.applySettings();
    leafHaptics.applySettings();
    WidgetsBinding.instance.addObserver(_ReadingDurabilityObserver());
    runApp(const Leaf());
    // Defer optional audio synthesis and history GC until after the first frame
    // so they do not contend with initial shelf layout and rasterization.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Timer(const Duration(milliseconds: 250), () {
        if (leafSound.enabled) leafSound.warmUp();
        unawaited(customFontStore.ensureAllRegistered());
        _scheduleDeferredHistoryPrune();
      });
    });
  } catch (_) {
    runApp(
      const CupertinoApp(
        home: CupertinoPageScaffold(
          child: Center(child: Text('无法读取本地档案，已停止写入。')),
        ),
      ),
    );
  }
}

