import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:turncast/core/forecast.dart';
import 'package:turncast/core/history.dart';
import 'package:turncast/core/registry.dart';
import 'package:turncast/core/snapshot.dart';
import 'package:turncast/comparisons.dart';
import 'package:turncast/model_config.dart';

void main() {
  late Directory tmp;
  late History db;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('turncast-snapshot-');
    db = History(libraryPath(tmp.resolveSymbolicLinksSync()));
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  String stamp(int ms) =>
      DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String();
  Json event(String turn) => {
    'agent': 'codex',
    'session': 'demo',
    'turn': turn,
    'time': 100,
    'prompt': '列表加排序',
    'answer': '测试通过。',
    'cwd': '/demo',
  };
  Json candidate(int n) => {
    'thread': 's$n',
    'source': 'r$n',
    'user': '添加列表排序',
    'assistant': '已完成排序',
    'actual_next_user': '再加一组测试 $n',
    'finished': stamp(3),
    'seen': stamp(4),
    'available': stamp(5),
    'project': 'example',
  };

  test(
    'Replay re-ranks a self-contained pool after original logs are gone',
    () {
      final target = event('a');
      final candidates = [
        for (int n = 7; n > 0; n--) candidate(n),
        candidate(8)..['available'] = stamp(100),
        candidate(9)..['available'] = stamp(103),
        candidate(10)..['thread'] = 'demo',
        candidate(11)..['available'] = 'bad',
      ];
      final row = {
        ...target,
        ...buildForecast(target, [target], candidates),
      };
      final other = {
        ...target,
        ...buildForecast(target, [target], candidates.reversed.toList()),
      };
      expect(row['inputHash'], other['inputHash']);
      expect(row['examples'].length, 5);
      db.change((doc) {
        doc['rows'] = [row, other];
      });
      final doc = db.read();
      expect(doc['catalog'].length, 7);
      expect(doc['rows'][0].containsKey('_candidates'), isFalse);
      final restored = doc['rows'][0] as Json;
      final replay = replaySnapshot(restored, doc['catalog']);
      expect(replay, isNot(contains('再加一组测试 8')));
      expect(replay, isNot(contains('再加一组测试 7')));
      expect(replay, isNot(contains('catalog')));
      final catalog = doc['catalog'] as Json;
      catalog.remove(catalog.keys.first);
      expect(() => replaySnapshot(restored, catalog), throwsFormatException);
      restored['conversation'][0]['content'] = '被修改';
      expect(() => savedPrompt(restored), throwsFormatException);
      db.clear();
      expect(db.read().containsKey('catalog'), isFalse);
    },
  );

  test('Only earlier model suggestions quoted by the assistant are masked', () {
    const quote = '检查翻页时的重复结果';
    final target = event('b')
      ..['answer'] = '上次猜的是「$quote」。'
      ..['prompt'] = quote;
    Json previous(int t) => {
      ...event('a'),
      'primaryModel': {'time': t},
      'suggestion': quote,
    };
    Json prepare(Json old) =>
        buildForecast(target, [target], [], previous: [old]);
    final result = prepare(previous(99));
    expect(result['echoesRemoved'], 1);
    expect(result['prompt'], quote);
    expect(result['answer'], isNot(contains(quote)));
    expect(prepare(previous(100))['echoesRemoved'], 0);
    expect(prepare(previous(1)..['session'] = 'elsewhere')['echoesRemoved'], 0);
  });

  test('Comparisons are tied to the input and archived on regeneration', () {
    final target = event('a');
    final row = {
      ...target,
      ...buildForecast(target, [target], [candidate(1)]),
    };
    saveComparison(row, Provider.deepseek.preset(Wire.responses), '新建议', 30);
    expect(row['cloudMeta']['hash'], row['inputHash']);
    expect(row['cloudMeta']['settings']['reasoning']['effort'], 'high');
    expect(row['cloudMeta']['settings'].containsKey('input'), isFalse);
    archiveForecast(row);
    expect(row['cloud'], isNull);
    db.change((doc) {
      doc['links'] = [row];
    });
    final doc = db.read();
    expect(
      replaySnapshot(doc['links'][0]['previousForecasts'][0], doc['catalog']),
      savedPrompt(row),
    );
  });

  for (final missed in [true, false]) {
    test('Stop attributes only adjacent user input, missed=$missed', () {
      final home = tmp.resolveSymbolicLinksSync();
      final file = File('$home/.codex/sessions/rollout-demo.jsonl')
        ..createSync(recursive: true);
      Json packet(String id) => {
        'session_id': 'demo',
        'turn_id': id,
        'hook_event_name': 'Stop',
        'transcript_path': file.path,
        'last_assistant_message': '已完成',
      };
      db.record(Agent.codex, packet('a'), '初始指令', now: 10);
      final payloads = [
        for (final id in ['a', if (missed) 'b']) ...[
          {'type': 'task_started', 'turn_id': id},
          {'type': 'task_complete', 'turn_id': id},
        ],
        {'type': 'task_started', 'turn_id': 'c'},
        {'type': 'user_message', 'message': '再测一次'},
      ];
      file.writeAsStringSync(
        payloads
            .map(
              (p) => jsonEncode({
                'type': 'event_msg',
                'payload': p,
                'timestamp': stamp(40),
              }),
            )
            .join('\n'),
      );
      final next = packet('c')..['_previousTurn'] = 'a';
      db.record(
        Agent.codex,
        next,
        currentPrompt(home, Agent.codex, next),
        now: 90,
      );
      final old = db.read()['rows'].last;
      expect(old['actual'], missed ? null : '再测一次');
      expect(old['actualAt'], missed ? null : 40);
      expect(old['recordedAt'], missed ? null : 90);
    });
  }
}
