import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:turncast/core/thread.dart';
import 'package:turncast/core/history.dart';
import 'package:turncast/core/registry.dart';
import 'package:turncast/main.dart';
import 'package:turncast/remote.dart';

const id = '00000000-0000-4000-8000-000000000001';
const bare = 'codex://threads/$id';
const link = '[演示项目]($bare)';
void main() {
  late Directory d;
  late String home;
  late File file;
  setUp(() {
    d = Directory.systemTemp.createTempSync('turncast-link-');
    home = d.resolveSymbolicLinksSync();
    file = File(
      '$home/.codex/sessions/2026/12/26/rollout-2026-12-26T00-41-39-$id.jsonl',
    )..createSync(recursive: true);
    final messages = <String>[];
    void add(String ty, Json data) => messages.add(
      jsonEncode({
        'type': ty,
        'timestamp': '2026-12-26T00:41:39Z',
        'payload': data,
      }),
    );
    add('session_meta', {'id': id, 'cwd': '/project/Turncast'});
    for (int i = 1; i <= 12; i++) {
      add('event_msg', {'type': 'task_started', 'turn_id': '$i'});
      add('response_item', {'role': 'developer', 'content': 'not-visible'});
      add('event_msg', {
        'type': 'item_completed',
        'item': {
          'type': 'UserMessage',
          'content': [
            {'type': 'text', 'text': '需求 $i'},
          ],
        },
      });
      add('event_msg', {
        'type': 'item_completed',
        'item': {'type': 'CommandExecution', 'text': 'tool-private'},
      });
      add('event_msg', {
        'type': 'task_complete',
        'turn_id': '$i',
        'last_agent_message': '已完成修改 $i，测试通过',
      });
    }
    add('event_msg', {'type': 'task_started', 'turn_id': 'pending'});
    add('event_msg', {'type': 'user_message', 'message': 'incomplete'});
    file.writeAsStringSync(messages.join('\n'));
  });
  tearDown(() => d.deleteSync(recursive: true));
  test('Accepts Markdown and direct links, refuses paths and ambiguities', () {
    expect(threadId(bare), id);
    expect(threadId(link), id);
    for (final bad in [
      'codex://threads/../../etc',
      'codex://threads/123',
      '$link $bare',
      'https://example.com/$bare',
    ]) {
      expect(() => threadId(bad), throwsFormatException);
    }
  });
  test(
    'Restricts selection to completed turns; no later, hidden or tool messages in remote preview',
    () async {
      final history = await readThread(home, link);
      expect(history.length, 12);
      final result = predictAt(history.take(10).toList(), []);
      final request = remoteData(result);
      expect(result['index'], 10);
      expect(nextInput(history, '10'), '需求 11');
      expect(nextInput(history, '12'), isNull);
      expect(nextInput([...history.take(10), history.last], '10'), isNull);
      expect(result['prior'], hasLength(7));
      expect(request, contains('需求 3'));
      expect(request, contains('需求 10'));
      for (final excluded in [
        '需求 11',
        '已完成修改 11',
        '需求 2',
        'not-visible',
        'tool-private',
        'incomplete',
      ]) {
        expect(request, isNot(contains(excluded)));
      }
      final db = History(libraryPath(home));
      for (int i = 0; i < 2; i++) {
        db.change((doc) => saveAnalysis(doc, result));
      }
      expect(db.read()['links'], hasLength(1));
      expect(db.read()['rows'], isEmpty);
      db.clear();
      expect(db.read()['links'], isEmpty);
    },
  );
  test(
    'Archived zst sessions can be decoded',
    () async {
      final compressed = File(
        '$home/.codex/archived_sessions/rollout-old-$id.jsonl.zst',
      )..parent.createSync(recursive: true);
      final res = Process.runSync('zstd', [
        '-q',
        file.path,
        '-o',
        compressed.path,
      ]);
      expect(res.exitCode, 0);
      file.deleteSync();
      final rows = await readThread(home, bare);
      expect(rows.last['answer'], '已完成修改 12，测试通过');
    },
    skip:
        !File('/opt/homebrew/bin/zstd').existsSync() &&
        !File('/usr/local/bin/zstd').existsSync(),
  );
  testWidgets(
    'Pastes a real Markdown link and saves the selected forecast from the dialog',
    (tester) async {
      tester.view.physicalSize = const Size(1120, 744);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final db = History(libraryPath(home));
      db.mark(Agent.codex, true);
      await tester.pumpWidget(Turncast(testHome: home));
      await tester.pumpAndSettle();
      await tester.tap(find.text('从链接预测'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, link);
      await tester.pump();
      final button = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, '读取会话'),
      );
      await tester.runAsync(() async {
        await (button.onPressed! as Future<void> Function())().timeout(
          const Duration(seconds: 12),
        );
      });
      await tester.pumpAndSettle();
      expect(find.textContaining('12 个已完成回合'), findsOneWidget);
      expect(find.text('第 12 轮后的预测'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('turn-10')));
      await tester.pumpAndSettle();
      expect(find.text('第 11 轮后的预测'), findsOneWidget);
      expect(db.read()['links'], isNull);
      await tester.tap(find.text('仅保存本地建议'));
      await tester.pumpAndSettle();
      expect(find.text('链接 · 第 11 轮'), findsOneWidget);
      final saved = db.read()['links'].single as Json;
      expect(saved['index'], 11);
      expect(remoteData(saved), isNot(contains('需求 12')));
      await tester.ensureVisible(find.text('核对下一句'));
      await tester.pumpAndSettle();
      final verify = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, '核对下一句'),
      );
      await tester.runAsync(() async {
        await (verify.onPressed! as Future<void> Function())().timeout(
          const Duration(seconds: 12),
        );
      });
      await tester.pumpAndSettle();
      expect(find.text('关闭差异高亮'), findsOneWidget);
      expect(db.file.readAsStringSync(), isNot(contains('需求 12')));
      expect(db.read()['links'].single['session'], id);
      expect(db.read()['rows'], isEmpty);
    },
  );
  for (final ordered in [false, true]) {
    testWidgets(
      'Link mode ordered=$ordered previews and sends exactly the selected input',
      (tester) async {
        final title = ordered ? '确认 Native 预测' : '确认动态预测';
        tester.view.physicalSize = const Size(1120, 744);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final db = History(libraryPath(home))..mark(Agent.codex, true);
        final sent = <String>[];
        await tester.pumpWidget(
          Turncast(
            testHome: home,
            requester:
                (
                  config,
                  key,
                  prompt, {
                  nativeMode = false,
                  timeout = const Duration(seconds: 100),
                }) async {
                  expect(nativeMode, ordered);
                  sent.add(prompt);
                  return '请核对交付物。';
                },
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('从链接预测'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).last, link);
        final read = tester.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, '读取会话'),
        );
        await tester.runAsync(() async {
          await (read.onPressed! as Future<void> Function())();
        });
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('turn-10')));
        await tester.pumpAndSettle();
        if (ordered) {
          await tester.ensureVisible(find.text('Native'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Native'));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('生成预测'));
        for (int i = 0; i < 60 && find.text(title).evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 80));
          await tester.runAsync(
            () async => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
        }
        await tester.pumpAndSettle();
        expect(find.text(title), findsOneWidget);
        expect(sent, isEmpty);
        final prompt = tester
            .widgetList<SelectableText>(find.byType(SelectableText))
            .map((w) => w.data ?? '')
            .firstWhere((s) => s.contains('This is an app-generated request'));
        expect(prompt, contains('需求 11'));
        expect(prompt, isNot(contains('需求 12')));
        await tester.enterText(
          find.byKey(const ValueKey('API Key')),
          'only-for-test',
        );
        await tester.tap(find.text('发送并预测'));
        await tester.pumpAndSettle();
        expect(sent, [prompt]);
        final result = db.read()['links'].single as Json;
        expect(predictionPrompt(result), prompt);
        expect(result['suggestion'], '请核对交付物。');
        expect(result['primaryModel']['automatic'], false);
        expect(result['mode'], ordered ? 'native' : 'enhanced');
        if (ordered) {
          expect(nativeMessages(prompt), hasLength(23));
          expect(result['examples'], isEmpty);
        } else {
          expect(result['prior'], hasLength(7));
        }
        expect(db.file.readAsStringSync(), isNot(contains('only-for-test')));
      },
    );
  }

  testWidgets('Opens link sheet and validates a bad link', (tester) async {
    tester.view.physicalSize = const Size(940, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    History(libraryPath(home)).mark(Agent.codex, true);
    await tester.pumpWidget(Turncast(testHome: home));
    await tester.pumpAndSettle();
    await tester.tap(find.text('从链接预测'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'bad link');
    await tester.tap(find.text('读取会话'));
    await tester.pumpAndSettle();
    expect(find.textContaining('请粘贴一条'), findsOneWidget);
  });
}
