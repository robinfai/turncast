import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:turncast/main.dart';
import 'package:turncast/core/registry.dart';
import 'package:turncast/core/history.dart';
import 'package:turncast/core/predict.dart';
import 'package:turncast/remote.dart';

Json stop(String session, int turn, {String answer = '已修复窗口，测试全部通过。'}) => {
  'hook_event_name': 'Stop',
  'session_id': session,
  'turn_id': 't$turn',
  if (turn > 1) '_previousTurn': 't${turn - 1}',
  'cwd': '/test/project',
  'last_assistant_message': answer,
};

void main() {
  late Directory dir;
  late History db;
  late String home;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('turncast-test-');
    home = dir.resolveSymbolicLinksSync();
    db = History(libraryPath(home));
  });
  tearDown(() => dir.deleteSync(recursive: true));
  for (final a in Agent.values) {
    test('Preserves unrelated hooks and detects reinstallation of ${a.name}', () {
      final reg = Registry(home, a);
      reg.config.parent.createSync();
      const orig =
          '{"custom":1,"hooks":{"Stop":[{"hooks":[{"type":"command","command":"other"}]}]}}';
      reg.config.writeAsStringSync(orig);
      expect(reg.setInstalled(true), isTrue);
      expect(reg.installed(), isTrue);
      expect(reg.setInstalled(true), isFalse);
      expect(reg.setInstalled(false), isTrue);
      expect(jsonDecode(reg.config.readAsStringSync()), jsonDecode(orig));
      reg.config.writeAsStringSync('{"hooks":[]}');
      expect(() => reg.setInstalled(true), throwsFormatException);
      expect(reg.config.readAsStringSync(), '{"hooks":[]}');
    });
  }
  test('Codex reads current public user message only', () {
    final f = File('$home/.codex/sessions/rollout-test-id.jsonl')
      ..createSync(recursive: true);
    final messages = [
      {
        'type': 'event_msg',
        'payload': {'type': 'task_started', 'turn_id': 't1'},
      },
      {
        'type': 'event_msg',
        'payload': {'type': 'user_message', 'message': 'old'},
      },
      {
        'type': 'event_msg',
        'payload': {'type': 'task_started', 'turn_id': 't2'},
      },
      {
        'type': 'event_msg',
        'payload': {
          'type': 'item_completed',
          'item': {
            'type': 'UserMessage',
            'content': [
              {'type': 'text', 'text': '修改配色'},
            ],
          },
        },
      },
      {
        'type': 'response_item',
        'payload': {'role': 'user', 'content': 'ignore'},
      },
    ];
    f.writeAsStringSync(messages.map(jsonEncode).join('\n'));
    final pkt = stop('test-id', 2)..['transcript_path'] = f.path;
    expect(currentPrompt(home, Agent.codex, pkt), '修改配色');
    pkt['turn_id'] = 't1';
    expect(currentPrompt(home, Agent.codex, pkt), '');
    pkt['transcript_path'] = '/etc/passwd';
    expect(currentPrompt(home, Agent.codex, pkt), '');
  });
  test('Claude skips tool results', () {
    final f = File('$home/.claude/projects/session-id.jsonl')
      ..createSync(recursive: true);
    f.writeAsStringSync(
      [
        for (final msg in [
          '评审修改',
          [
            {'type': 'tool_result', 'content': 'ignore'},
          ],
        ])
          jsonEncode({
            'type': 'user',
            'sessionId': 'session-id',
            'message': {'content': msg},
          }),
      ].join('\n'),
    );
    expect(
      currentPrompt(
        home,
        Agent.claude,
        stop('session-id', 1)..['transcript_path'] = f.path,
      ),
      '评审修改',
    );
  });
  test('Duplicates, pause, sensitive content and foreign agents', () {
    db.mark(Agent.codex, true);
    for (final _ in [1, 2]) {
      db.record(Agent.codex, stop('a', 1), '修复');
    }
    db.pause(Agent.codex, true);
    db.record(Agent.codex, stop('a', 2), 'x');
    db.pause(Agent.codex, false);
    db.record(Agent.codex, stop('a', 3)..['stop_hook_active'] = true, 'x');
    expect(db.read()['rows'], hasLength(1));
    db.record(
      Agent.claude,
      stop('a', 1, answer: 'API_KEY=hidden-value'),
      'password=secret',
    );
    expect(db.read()['rows'], hasLength(2));
    expect(db.file.readAsStringSync(), isNot(contains('hidden-value')));
    expect(db.file.readAsStringSync(), isNot(contains('secret')));
    expect(db.read()['rows'][0]['engine'], '隐私过滤');
    db.clear();
    expect(db.read()['rows'], isEmpty);
  });
  test(
    'Only older events in different sessions can predict the next input',
    () {
      db.record(Agent.codex, stop('old', 1), '修复窗口', now: 1);
      db.record(Agent.codex, stop('old', 2, answer: '已安装'), '装到手机看看', now: 2);
      db.record(Agent.codex, stop('new', 3), '修复窗口', now: 3);
      final r = (db.read()['rows'] as List).cast<Json>();
      expect(r.first['suggestion'], '装到手机看看');
      expect(r.first['engine'], '动态记忆');
      expect(retrieve({...r.first, 'time': 2}, r), isEmpty);
      expect(retrieve({...r.first, 'session': 'old'}, r), isEmpty);
      expect(retrieve({...r.first, 'agent': 'claude'}, r), isEmpty);
      final payload = jsonDecode(remoteData(r.first));
      expect(
        payload.keys,
        unorderedEquals(['user_preference_notes', 'conversation']),
      );
      expect(
        payload['user_preference_notes']['past_examples']
            .single['actual_next_user'],
        '装到手机看看',
      );
      expect(remoteData(r.first), isNot(contains('/test/project')));
    },
  );
  testWidgets('Search, switch agent, pause and remove only Turncast', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(940, 590);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Registry(home, Agent.codex).setInstalled(true);
    db.mark(Agent.codex, true);
    db.record(
      Agent.codex,
      stop('aa12abcd-1234-5678-9101-abcdefghijk', 1),
      '修复',
    );
    await tester.pumpWidget(Turncast(testHome: home));
    await tester.pumpAndSettle();
    expect(find.text('下一句预测'), findsOneWidget);
    expect(find.text('主线提交推送'), findsWidgets);
    await tester.enterText(find.byType(TextField), 'abc-not-found');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的记录'), findsOneWidget);
    await tester.tap(find.text('Claude Code'));
    await tester.pumpAndSettle();
    expect(find.text('等待新的会话回合'), findsOneWidget);
    await tester.tap(find.text('Hook 管理'));
    await tester.pumpAndSettle();
    expect(find.text('已收到事件'), findsOneWidget);
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(db.read()['agents']['codex']['paused'], true);
    await tester.tap(find.text('移除注册'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('移除'));
    await tester.pumpAndSettle();
    expect(Registry(home, Agent.codex).installed(), isFalse);
  });
}
