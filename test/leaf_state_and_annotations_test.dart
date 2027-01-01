import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:leaf/annotation_anchor.dart';
import 'package:leaf/annotation_index.dart';
import 'package:leaf/engine.dart';
import 'package:leaf/main.dart' as app;
import 'package:leaf/reading_state_io.dart';

const _bookId = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

Map<String, dynamic> _book([Map<String, dynamic> extra = const {}]) => {
  'title': '测试书',
  'author': '作者',
  'group': '',
  'recent': 0,
  'type': 'txt',
  'length': 100,
  'pos': 10,
  'marks': <dynamic>[],
  ...extra,
};

Map<String, dynamic> _validState() => {
  'version': 1,
  'books': <String, dynamic>{_bookId: _book()},
  'settings': <String, dynamic>{
    'size': 19,
    'height': 1.68,
    'word': 0,
    'letter': 0,
    'margin': 24,
    'mode': 1,
    'paper': 0,
    'sort': 0,
    'annual': 2024,
    'daily': 0,
    'appearance': 'light',
    'indent': -1,
  },
  'events': <dynamic>[
    {
      'id': _bookId,
      'k': 'k1',
      'day': '2024-02-29',
      'hour': 12,
      'ms': 5000,
      't': 1000,
      'tzOffsetMs': 28800000,
      'visit': 'v1',
      'a': 0,
      'b': 100,
    },
  ],
};

Map<String, dynamic> _annotation(int a, String quote, {bool pending = false}) => {
  'a': a,
  'b': a + quote.length,
  'q': quote,
  'color': 1,
  'note': '',
  'day': '2024-02-29',
  if (pending) 'anchorPending': true,
};

void main() {
  group('批注锚点与索引', () {
    test('anchorSlice 不切断 UTF-16 代理对', () {
      const text = 'A𠀀B';
      expect(anchorSlice(text, 0, 1), 'A');
      expect(anchorSlice(text, 1, 3), '𠀀');
      expect(anchorSlice(text, 1, 2), '');
      expect(anchorSlice(text, 2, 3), '');
      expect(anchorSlice(text, 3, 4), 'B');
    });

    test('verifiedAnnotationOffset 同时验证范围、原文与左右上下文', () {
      const text = '甲乙丙丁戊己庚辛';
      final row = {
        'a': 2,
        'b': 4,
        'q': '丙丁',
        'left': '乙',
        'right': '戊',
      };
      expect(verifiedAnnotationOffset(text, row), 2);
      expect(verifiedAnnotationOffset(text, {...row, 'left': '甲'}), isNull);
      expect(verifiedAnnotationOffset(text, {...row, 'right': '己'}), isNull);
      expect(verifiedAnnotationOffset(text, {...row, 'b': 5}), isNull);
      expect(
        verifiedAnnotationOffset(text, {...row, 'anchorPending': true}),
        isNull,
      );
      expect(verifiedAnnotationOffset(text, {...row, 'a': -1}), isNull);
    });

    test('relocateAnnotation 只在唯一且上下文匹配时迁移', () {
      const text = '甲乙丙丁戊己庚辛壬癸';
      expect(relocateAnnotation(text, {'q': '丙丁'}), 2);
      expect(
        relocateAnnotation(text, {'q': '丙丁', 'left': '乙', 'right': '戊'}),
        2,
      );
      expect(
        relocateAnnotation(text, {'q': '丙丁', 'left': '错误'}),
        isNull,
      );
      expect(relocateAnnotation(text, {'q': '不存在'}), isNull);
      expect(relocateAnnotation(text, {'q': ''}), isNull);
      expect(relocateAnnotation('甲乙甲乙', {'q': '甲乙'}), isNull);
      expect(relocateAnnotation('甲乙丙甲乙', {'q': '甲乙', 'left': '丙'}), 3);
    });

    test('AnnotationIndex 过滤失效/待定锚点并按原始顺序返回重叠项', () {
      const text = '甲乙丙丁戊己庚辛壬癸';
      final first = _annotation(2, '丙丁');
      final second = _annotation(3, '丁戊');
      final rows = <dynamic>[
        first,
        _annotation(0, '甲', pending: true),
        second,
        _annotation(4, '错误原文'),
        {'a': 0, 'b': 2, 'q': '甲丙', 'color': 0},
      ];
      final index = AnnotationIndex(rows);
      expect(index.overlap(3, 4, text), [first, second]);
      expect(index.overlap(3, 4, text).reversed, [second, first]);
      expect(index.overlap(4, 5, text), [second]);
      expect(index.overlap(5, 6, text), isEmpty);
      expect(index.overlap(0, 1, text), isEmpty);
      expect(index.overlap(9, 9, text), isEmpty);
      expect(index.overlap(0, text.length, text), [first, second]);
    });

    test('upgradeEpubAnchors 迁移旧标记与位置并保留 legacy 备份', () {
      final book = plain('书', '甲乙丙丁戊己庚辛壬癸');
      final data = <String, dynamic>{
        'length': 20,
        'pos': 6,
        'posQuote': '庚辛',
        'marks': <dynamic>[
          {'a': 8, 'q': '丙丁', 'color': 1, 'note': '旧笔记', 'day': '2024-01-01'},
          {'a': 0, 'q': '不存在', 'color': 2, 'note': '', 'day': '2024-01-01'},
        ],
      };
      app.upgradeEpubAnchors(book, data);
      expect(data['epubLayout'], 2);
      expect(data['length'], 10);
      expect(data['pos'], 6);
      final marks = data['marks'] as List;
      expect(marks[0]['a'], 2);
      expect(marks[0]['b'], 4);
      expect(marks[0].containsKey('anchorPending'), isFalse);
      expect(marks[1]['anchorPending'], isTrue);
      final legacy = data['epubLegacy'] as Map;
      expect(legacy['length'], 20);
      expect(legacy['pos'], 6);
      expect((legacy['marks'] as List).first['a'], 8);
      final before = jsonEncode(data);
      app.upgradeEpubAnchors(book, data);
      expect(jsonEncode(data), before);
    });

    test('upgradeEpubAnchors 缺失引文时按最近锚点或比例回退', () {
      final book = plain('书', '甲乙丙丁戊己庚辛壬癸');
      final nearest = <String, dynamic>{
        'length': 20,
        'pos': 7,
        'marks': <dynamic>[
          {'a': 8, 'q': '丙丁', 'color': 1, 'note': '', 'day': '2024-01-01'},
        ],
      };
      app.upgradeEpubAnchors(book, nearest);
      // 旧位置 7 → 新位置 1；旧锚点 8 → 新锚点 2（偏移 -6）。
      expect(nearest['pos'], 1);
      final scaled = <String, dynamic>{'length': 20, 'pos': 10, 'marks': <dynamic>[]};
      app.upgradeEpubAnchors(book, scaled);
      expect(scaled['pos'], 5);
      final clamped = <String, dynamic>{
        'length': 2,
        'pos': 99,
        'marks': <dynamic>[],
      };
      app.upgradeEpubAnchors(book, clamped);
      expect(clamped['pos'], 10);
    });
  });

  group('阅读档案结构校验', () {
    test('合法 v1 档案原样返回，包含文本与 PDF 书签', () {
      final state = _validState();
      final book = (state['books'] as Map)[_bookId] as Map;
      book['bookmarks'] = <dynamic>[
        {
          'kind': 'text',
          'offset': 5,
          'source': _bookId,
          'created': 1000,
          'before': '甲',
          'after': '乙',
          'section': null,
          'local': null,
        },
      ];
      expect(validateArchive(state), same(state));
      final pdfState = _validState();
      final pdfBook = (pdfState['books'] as Map)[_bookId] as Map;
      pdfBook['type'] = 'pdf';
      pdfBook['bookmarks'] = <dynamic>[
        {
          'kind': 'pdf',
          'offset': 99,
          'source': _bookId,
          'created': 1000,
          'before': null,
          'after': null,
          'section': null,
          'local': null,
        },
      ];
      pdfBook['marks'] = <dynamic>[];
      expect(validateArchive(pdfState), same(pdfState));
    });

    test('拒绝字段越界、重复键、无效日期与错误关联', () {
      void rejects(void Function(Map<String, dynamic>) mutate) {
        final state = _validState();
        mutate(state);
        expect(() => validateArchive(state), throwsFormatException);
      }

      rejects((state) => state['version'] = 2);
      rejects((state) {
        final book = (state['books'] as Map)[_bookId] as Map;
        book['pos'] = 101;
      });
      rejects((state) => state['settings'] = {'size': 100});
      rejects((state) {
        final book = (state['books'] as Map)[_bookId] as Map;
        book['marks'] = <dynamic>[
          {'a': 0, 'b': 2, 'q': '甲', 'color': 1, 'note': '', 'day': '2024-02-29'},
        ];
      });
      rejects((state) {
        final book = (state['books'] as Map)[_bookId] as Map;
        book['marks'] = <dynamic>[
          {'a': 0, 'b': 1, 'q': '甲', 'color': 6, 'note': '', 'day': '2024-02-29'},
        ];
      });
      rejects((state) {
        final book = (state['books'] as Map)[_bookId] as Map;
        book['marks'] = <dynamic>[
          {'a': 0, 'b': 1, 'q': '甲', 'color': 1, 'note': '', 'day': '2023-02-29'},
        ];
      });
      rejects((state) {
        final event = (state['events'] as List).first as Map;
        event['day'] = '2024-02-30';
      });
      rejects((state) {
        final event = (state['events'] as List).first as Map;
        event['hour'] = 24;
      });
      rejects((state) {
        final event = (state['events'] as List).first as Map;
        event['id'] = 'b' * 64;
      });
      rejects((state) {
        final events = state['events'] as List;
        events.add(Map<String, dynamic>.of(events.first as Map<String, dynamic>));
      });
      rejects((state) {
        final book = (state['books'] as Map)[_bookId] as Map;
        book['bookmarks'] = <dynamic>[
          {
            'kind': 'text',
            'offset': 5,
            'source': 'b' * 64,
            'created': 1000,
            'before': '甲',
            'after': '乙',
          },
        ];
      });
      rejects((state) {
        final book = (state['books'] as Map)[_bookId] as Map;
        book['bookmarks'] = <dynamic>[
          {
            'kind': 'text',
            'offset': 5,
            'source': _bookId,
            'created': 1000,
            'before': '甲',
            'after': '乙',
          },
          {
            'kind': 'text',
            'offset': 5,
            'source': _bookId,
            'created': 1001,
            'before': '甲',
            'after': '乙',
          },
        ];
      });
    });
  });

  group('原子状态写入与异步检查点', () {
    late RowData oldDb;
    late Directory temp;

    setUp(() {
      oldDb = app.db;
      temp = Directory.systemTemp.createTempSync('leaf-state-io-');
      app.root = temp.path;
      app.db = _validState();
    });

    tearDown(() {
      app.db = oldDb;
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });

    test('atomic 写临时文件后替换，persist 可往返校验', () {
      final target = File('${temp.path}/data');
      app.atomic(target, utf8.encode('第一版'));
      expect(target.readAsStringSync(), '第一版');
      expect(File('${target.path}.new').existsSync(), isFalse);
      app.atomic(target, utf8.encode('第二版'));
      expect(target.readAsStringSync(), '第二版');
      expect(File('${target.path}.new').existsSync(), isFalse);

      expect(app.persist(), isTrue);
      final saved = jsonDecode(File('${temp.path}/state').readAsStringSync());
      expect(validateArchive(saved), same(saved));
      expect((saved as Map)['version'], 1);
      expect(File('${temp.path}/state.new').existsSync(), isFalse);
    });

    test('写入失败返回 false、设置用户错误且不留下半成品', () {
      final blocker = File('${temp.path}/blocker')..writeAsStringSync('x');
      app.root = '${blocker.path}/nested';
      expect(app.persist(), isFalse);
      expect(app.failure.value, contains('无法保存'));
      expect(File('${temp.path}/state').existsSync(), isFalse);
      expect(
        () => app.atomic(File('${temp.path}/missing/x'), [1]),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('ReadingStateWriter 成功后发布完整 JSON 且清理临时文件', () async {
      final results = <bool>[];
      final writer = ReadingStateWriter(onResult: results.add);
      final dest = '${temp.path}/checkpoint';
      writer.request(dest, () => {'version': 1, 'value': '第一版'});
      writer.expedite();
      await writer.settled;
      expect(results, [true]);
      expect(jsonDecode(File(dest).readAsStringSync()), {
        'version': 1,
        'value': '第一版',
      });
      expect(
        temp.listSync().whereType<File>().where((f) => f.path.contains('.pending-')),
        isEmpty,
      );
    });

    test('较新的检查点覆盖排队中的旧检查点，旧结果不发布', () async {
      final results = <bool>[];
      final first = Completer<void>();
      final calls = <String>[];
      final writer = ReadingStateWriter(
        onResult: results.add,
        stage: (path, data) {
          calls.add(data['gen'] as String);
          if (data['gen'] == 'g1') return first.future;
          File(path).writeAsStringSync(jsonEncode(data));
          return Future.value();
        },
      );
      final dest = '${temp.path}/checkpoint';
      writer.request(dest, () => {'gen': 'g1'});
      writer.expedite();
      await Future<void>.delayed(Duration.zero);
      writer.request(dest, () => {'gen': 'g2'});
      first.complete();
      await writer.settled;
      expect(calls, ['g1', 'g2']);
      expect(results, [true]);
      expect(jsonDecode(File(dest).readAsStringSync()), {'gen': 'g2'});
    });

    test('阶段写入失败保留旧文件并上报失败', () async {
      final dest = '${temp.path}/checkpoint';
      File(dest).writeAsStringSync('旧内容');
      final results = <bool>[];
      final writer = ReadingStateWriter(
        onResult: results.add,
        stage: (path, data) => Future.error(const FileSystemException('磁盘已满')),
      );
      writer.request(dest, () => {'gen': 'new'});
      writer.expedite();
      await writer.settled;
      expect(results, [false]);
      expect(File(dest).readAsStringSync(), '旧内容');
    });

    test('invalidate 取消尚未调度的检查点', () async {
      var called = false;
      final results = <bool>[];
      final writer = ReadingStateWriter(
        onResult: results.add,
        stage: (path, data) async {
          called = true;
        },
      );
      writer.request('${temp.path}/checkpoint', () => {'gen': 'old'});
      writer.invalidate();
      await writer.settled;
      expect(called, isFalse);
      expect(results, isEmpty);
      expect(File('${temp.path}/checkpoint').existsSync(), isFalse);
    });

    test('超过 384 条事件走分块 isolate 写入并保持 JSON 完整', () async {
      final results = <bool>[];
      final writer = ReadingStateWriter(onResult: results.add);
      final dest = '${temp.path}/large-state';
      final events = [for (var i = 0; i < 500; i++) {'k': 'k$i', 'n': i}];
      writer.request(dest, () => {
        'version': 1,
        'historyStore': 'h' * 33,
        'events': events,
      });
      writer.expedite();
      await writer.settled;
      expect(results, [true]);
      final decoded = jsonDecode(File(dest).readAsStringSync()) as Map;
      expect(decoded['version'], 1);
      expect((decoded['events'] as List).length, 500);
      expect((decoded['events'] as List).first, {'k': 'k0', 'n': 0});
      expect((decoded['events'] as List).last, {'k': 'k499', 'n': 499});
    });
  });
}
