import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:turncast/core/automatic.dart';
import 'package:turncast/core/forecast.dart';
import 'package:turncast/core/history.dart';
import 'package:turncast/core/mode.dart';
import 'package:turncast/core/registry.dart';
import 'package:turncast/core/snapshot.dart';
import 'package:turncast/core/thread.dart';
import 'package:turncast/model_config.dart';
import 'package:turncast/remote.dart';

const sid = '00000000-0000-4000-8000-000000000111';
void main() {
  late String home;
  late History db;
  late int now;
  late File transcript;
  const event = {
    'hook_event_name': 'Stop',
    'session_id': sid,
    'turn_id': 't1',
    'last_assistant_message': '已完成验收',
  };
  setUp(() {
    home = Directory.systemTemp
        .createTempSync('turncast-native-')
        .resolveSymbolicLinksSync();
    db = History(libraryPath(home))
      ..mark(Agent.codex, true)
      ..setAutomatic(true, mode: PredictionMode.native);
    now = DateTime.now().millisecondsSinceEpoch + 1000;
    transcript = File('$home/.codex/sessions/rollout-example-$sid.jsonl')
      ..createSync(recursive: true);
    final lines = <String>[];
    void line(String type, Json payload) => lines.add(
      jsonEncode({
        'timestamp': DateTime.fromMillisecondsSinceEpoch(
          now,
          isUtc: true,
        ).toIso8601String(),
        'type': type,
        'payload': payload,
      }),
    );
    void item(String kind, String content, [String? phase]) => line(
      'event_msg',
      {
        'type': 'item_completed',
        'item': {
          'type': kind,
          'phase': phase,
          'content': [
            {'type': kind == 'UserMessage' ? 'text' : 'Text', 'text': content},
          ],
        },
      },
    );
    line('session_meta', {'id': sid, 'source': 'cli'});
    line('event_msg', {'type': 'task_started', 'turn_id': 't1'});
    item('UserMessage', '开始验收');
    line('response_item', {'role': 'developer', 'content': 'hidden'});
    item('Reasoning', 'hidden');
    item('CommandExecution', 'hidden');
    item('AgentMessage', '正在验证进度', 'commentary');
    item('UserMessage', '还要测取消');
    item('AgentMessage', '已完成验收', 'final_answer');
    line('event_msg', {
      'type': 'task_complete',
      'turn_id': 't1',
      'last_agent_message': '已完成验收',
    });
    line('event_msg', {'type': 'task_started', 'turn_id': 't2'});
    item('UserMessage', '未来消息');
    line('event_msg', {
      'type': 'task_complete',
      'turn_id': 't2',
      'last_agent_message': '后来的答复',
    });
    transcript.writeAsStringSync(lines.join('\n'));
  });
  tearDown(() => Directory(home).deleteSync(recursive: true));
  test(
    'Native hook, link, adapters and offline replay keep the same ordered messages',
    () async {
      final pending = db.record(
        Agent.codex,
        event,
        '还要测取消',
        now: now,
        queue: true,
      )!;
      final prefix = await readCodexFile(transcript, sid, through: 't1');
      final native = predictAt(prefix, [], mode: PredictionMode.native);
      final enhanced = predictAt(prefix, []);
      expect(native['id'], isNot(enhanced['id']));
      final input = await prepareForecast((
        home: home,
        row: native,
        events: <Json>[],
      ));
      final prompt = savedPrompt(input);
      final messages = nativeMessages(prompt);
      expect(messages.map((m) => m['content']), [
        '开始验收',
        '正在验证进度',
        '还要测取消',
        '已完成验收',
        taskInstruction,
      ]);
      expect(prompt, isNot(contains('hidden')));
      expect(prompt, isNot(contains('未来消息')));
      expect(prompt, isNot(contains('past_examples')));
      for (final api in [
        automaticApi,
        Provider.openai.preset(Wire.chat),
        Provider.anthropic.preset(Wire.messages),
        Provider.ollama.preset(Wire.ollama),
        Provider.google.preset(Wire.gemini),
      ]) {
        final body = requestBody(api, prompt, nativeMode: true);
        final list =
            (body['messages'] ?? body['input'] ?? body['contents']) as List;
        final reply = api.wire == Wire.gemini ? 'model' : 'assistant';
        expect(list.map((m) => m['role']), [
          'user',
          reply,
          'user',
          reply,
          'user',
        ]);
        expect(jsonEncode(body), isNot(contains('past_examples')));
      }
      int calls = 0;
      await processStop((home: home, id: pending, key: 'key'), (
        config,
        key,
        p, {
        bool nativeMode = false,
        Duration timeout = Duration.zero,
      }) async {
        calls++;
        expect(nativeMode, true);
        expect(p, prompt);
        return '看下结果';
      });
      final row = db.read()['rows'].single as Json;
      expect(calls, 1);
      expect(row['job'], 'done');
      expect(row['suggestion'], '看下结果');
      expect(replaySnapshot(row, {}), prompt);
      expect(row['examples'], isEmpty);
      expect(row['snapshot']['pool'], isNull);
      expect(
        Directory(db.path).listSync().where((f) => f.path.contains('memory-v')),
        isEmpty,
      );
      archiveForecast(row);
      expect(replaySnapshot(row['previousForecasts'].single, {}), prompt);
      row['conversation'][0]['role'] = 'assistant';
      expect(() => savedPrompt(row), throwsFormatException);
    },
  );
  test(
    'Changing mode cancels the old claim, implicit mode is Enhanced',
    () async {
      expect(PredictionMode.of({}), PredictionMode.enhanced);
      final id = db.record(Agent.codex, event, '开始验收', now: now, queue: true)!;
      db.setAutomatic(true, mode: PredictionMode.enhanced);
      await processStop(
        (home: home, id: id, key: 'key'),
        (
          config,
          key,
          p, {
          bool nativeMode = false,
          Duration timeout = Duration.zero,
        }) async => fail('sent'),
      );
      expect(db.read()['rows'].single['job'], 'cancelled');
      expect(db.read()['rows'].single['mode'], 'native');
    },
  );
  test(
    'Native rejects unrelated roles, truncated messages and missing targets',
    () async {
      final p = jsonEncode([
        {'role': 'developer', 'content': 'x'},
        {'role': 'assistant', 'content': 'y'},
        {'role': 'user', 'content': taskInstruction},
      ]);
      expect(
        () => requestBody(automaticApi, p, nativeMode: true),
        throwsFormatException,
      );
      await expectLater(
        prepareForecast((
          home: home,
          row: <String, dynamic>{
            'mode': 'native',
            'agent': 'codex',
            'session': sid,
            'turn': 'missing',
          },
          events: <Json>[],
        )),
        throwsFormatException,
      );
      final row = {
        'agent': 'codex',
        'mode': 'native',
        'session': sid,
        'turn': 't1',
        'finished': DateTime.now().toIso8601String(),
      };
      expect(() => buildForecast(row, [row], []), throwsFormatException);
      final input = buildForecast(row, [
        {
          ...row,
          'timeline': [
            {'role': 'user', 'content': '请求'},
            for (int i = 0; i < 10; i++)
              {'role': 'assistant', 'content': '进' * 10000},
            {'role': 'assistant', 'content': '最后的回复'},
          ],
        },
      ], []);
      expect(input['trimmed'], true);
      expect(input['conversation'].first['content'], '请求');
      expect(input['conversation'].last['content'], '最后的回复');
      expect(input['conversation'].length, 8);
    },
  );
}
