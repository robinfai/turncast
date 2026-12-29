import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:turncast/core/automatic.dart';
import 'package:turncast/core/dynamic.dart';
import 'package:turncast/core/forecast.dart';
import 'package:turncast/core/history.dart';
import 'package:turncast/core/memory.dart';
import 'package:turncast/core/registry.dart';
import 'package:turncast/core/thread.dart';
import 'package:turncast/remote.dart' show ModelFailure, decodeSuggestion;
import 'package:turncast/model_config.dart';

const sid = '01890000-0000-7000-9000-000000000000';
String stamp(int ms) =>
    DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String();
Json record(String id, int when) => {
  'thread': id,
  'project': 'demo',
  'source': id,
  'user': '修改搜索框',
  'assistant': '完成搜索功能',
  'actual_next_user': '继续验收 $id',
  'finished': stamp(when - 1),
  'seen': stamp(when),
};

void main() {
  test(
    'A past-only pool controls both IDF and ranking, with one example per session',
    () {
      final messages = <Json>[
        {'role': 'user', 'content': '修改搜索框'},
        {'role': 'assistant', 'content': '已完成搜索，并通过测试。'},
      ];
      List<Json> rank(List<Json> rows) => dynamicExamples(
        messages,
        rows,
        session: sid,
        project: 'demo',
        cutoff: DateTime.parse(stamp(100)),
      );
      final older = [
        for (int i = 1; i <= 7; i++) record('s$i', i),
        record('s7', 8),
      ];
      final selected = rank(older);
      expect(selected.map((s) => s['session']), ['s7', 's6', 's5', 's4', 's3']);
      expect(
        rank([
          ...older,
          record(sid, 90),
          record('equal', 100),
          record('later', 101),
          record('copy', 20)..['assistant'] = messages.last['content'],
          record('reversed', 40)..['finished'] = stamp(55),
        ]),
        selected,
      );
      expect(rank([]), isEmpty);
    },
  );
  test(
    'Coalesces assistant continuations and preserves multiple user roles within 8 turns',
    () {
      final turns = <Json>[
        for (int i = 0; i < 12; i++)
          {
            'users': ['用户$i'],
            'answer': '回复$i',
            'sequence': i,
          },
        {
          'users': ['要求一', '要求二'],
          'answer': '整理完成',
          'sequence': 12,
        },
        {'users': [], 'noUser': true, 'answer': '补充', 'sequence': 13},
      ];
      final messages = visibleWindow(turns);
      expect(messages.length, 17);
      expect(messages.first['content'], '用户5');
      expect(messages.last['content'], '整理完成\n\n补充');
      expect(messages.reversed.skip(1).take(2).map((x) => x['content']), [
        '要求二',
        '要求一',
      ]);
      expect(visibleWindow([turns[0], turns[12]]).length, 3);
    },
  );
  test('The model returns exactly one line or no suggestion', () {
    expect(decodeSuggestion('{"suggestion":null}'), isNull);
    expect(decodeSuggestion('{"suggestion":"继续提交"}'), '继续提交');
    for (final value in [
      '第一条\n第二条',
      '{"other":1}',
      '["a","b"]',
      '{"suggestion":""}',
    ]) {
      expect(() => decodeSuggestion(value), throwsA(isA<ModelFailure>()));
    }
  });
  group('Stop to dynamic forecast', () {
    late Directory temp;
    late History db;
    late String home;
    late int now;
    late Json event;
    void log(String id, int start, {bool child = false}) {
      final file = File('$home/.codex/sessions/rollout-test-$id.jsonl')
        ..createSync(recursive: true);
      final data = <String>[];
      void add(int ms, Json v, [String type = 'event_msg']) => data.add(
        jsonEncode({'type': type, 'timestamp': stamp(ms), 'payload': v}),
      );
      add(start, {
        'source': 'cli',
        'id': id,
        'cwd': '/demo',
        if (child) 'forked_from_id': 'parent',
      }, 'session_meta');
      for (int i = 0; i < 3; i++) {
        final t = start + i * 600;
        add(t, {'type': 'task_started', 'turn_id': '$i'});
        add(t + 20, {
          'type': 'item_completed',
          'item': {
            'type': 'UserMessage',
            'content': [
              {
                'type': 'text',
                'text': i == 0
                    ? '列表按名称过滤'
                    : i == 1
                    ? '再加排序功能'
                    : '绝不能泄漏的目标输入',
              },
            ],
          },
        });
        add(t + 35, {
          'role': 'developer',
          'content': 'private-command',
        }, 'response_item');
        add(t + 50, {
          'type': 'task_complete',
          'turn_id': '$i',
          'last_agent_message': i == 0
              ? '已实现列表的名称过滤，验证了大小写和空搜索场景。'
              : '已对列表实现排序，验证通过且已增加回归测试。',
        });
      }
      file.writeAsStringSync(data.join('\n'));
    }

    setUp(() {
      temp = Directory.systemTemp.createTempSync('turncast-worker');
      home = temp.resolveSymbolicLinksSync();
      db = History(libraryPath(home))
        ..mark(Agent.codex, true)
        ..setAutomatic(true);
      now = DateTime.now().millisecondsSinceEpoch + 20;
      log(sid, now);
      for (int i = 1; i <= 7; i++) {
        log('${sid.substring(0, 35)}$i', now - i * 5000, child: i == 7);
      }
      event = {
        'hook_event_name': 'Stop',
        'session_id': sid,
        'turn_id': '1',
        'cwd': '/demo',
        'last_assistant_message': '排序实现。',
      };
    });
    tearDown(() => temp.deleteSync(recursive: true));
    test(
      'Both paths produce the same complete prompt. No answer, no fork, no double-send',
      () async {
        final pending = db.record(
          Agent.codex,
          event,
          '再加排序功能',
          now: now + 700,
          queue: true,
        )!;
        expect(
          db.record(Agent.codex, event, '再加排序功能', now: now + 710, queue: true),
          isNull,
        );
        final turns = await readThread(home, 'codex://threads/$sid');
        final link = predictAt(turns.take(2).toList(), []);
        final fields = await prepareForecast((
          home: home,
          row: link,
          events: <Json>[],
        ));
        final prompt = predictionPrompt(fields);
        expect(prompt, isNot(contains('绝不能泄漏的目标输入')));
        expect(prompt, isNot(contains('private-command')));
        expect(fields['examples'].length, 5);
        expect(
          fields['examples'].every((e) => !e['session'].endsWith('7')),
          true,
        );
        expect(fields['prior'], hasLength(1));
        final cache = await refreshIndex(home);
        expect(cache['updated'], 0);
        int calls = 0;
        Future<String> send(
          ModelConfig config,
          String key,
          String text, {
          bool nativeMode = false,
          Duration timeout = Duration.zero,
        }) async {
          calls++;
          expect(
            config.endpoint.toString(),
            'https://api.deepseek.com/responses',
          );
          expect(config.model, 'deepseek-flash');
          expect(text, prompt);
          expect(key, 'private-test');
          return '提交推送';
        }

        await processStop((home: home, id: pending, key: ''), send);
        expect(db.read()['rows'].first['job'], 'needsKey');
        expect(calls, 0);
        for (int i = 0; i < 2; i++) {
          await processStop((
            home: home,
            id: pending,
            key: 'private-test',
          ), send);
        }
        expect(calls, 1);
        final r = db.read()['rows'].first;
        expect(r['suggestion'], '提交推送');
        expect(r['primaryModel']['automatic'], true);
        expect(r['inputHash'], fingerprint(prompt));
        expect(db.file.readAsStringSync(), isNot(contains('private-test')));
      },
    );
    test(
      'Revoking automatic calls invalidates the queued job even after re-enabling',
      () async {
        final id = db.record(
          Agent.codex,
          event,
          '再加排序功能',
          now: now + 700,
          queue: true,
        )!;
        db.setAutomatic(false);
        await processStop(
          (home: home, id: id, key: 'test'),
          (
            c,
            k,
            p, {
            bool nativeMode = false,
            Duration timeout = Duration.zero,
          }) async => fail('sent'),
        );
        expect(
          db.record(
            Agent.codex,
            {...event, 'turn_id': '3'},
            'test',
            queue: true,
          ),
          isNull,
        );
        db.setAutomatic(true);
        await processStop(
          (home: home, id: id, key: 'test'),
          (
            c,
            k,
            p, {
            bool nativeMode = false,
            Duration timeout = Duration.zero,
          }) async => fail('sent'),
        );
        expect(db.record(Agent.claude, event, 'test', queue: true), isNull);
      },
    );
  });
}
