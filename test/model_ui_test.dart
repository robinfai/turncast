import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:turncast/core/history.dart';
import 'package:turncast/core/registry.dart';
import 'package:turncast/main.dart';
import 'package:turncast/model_config.dart';
import 'package:turncast/remote.dart';

void main() {
  testWidgets(
    'Model picker, connection probe, secret isolation and one-record consent',
    (tester) async {
      final folder = Directory.systemTemp.createTempSync('turncast-models');
      addTearDown(() => folder.deleteSync(recursive: true));
      final home = folder.resolveSymbolicLinksSync();
      final db = History(libraryPath(home));
      db.record(Agent.claude, {
        'hook_event_name': 'Stop',
        'session_id': 'test-models',
        'turn_id': '1',
        'last_assistant_message': '已实现。',
        'cwd': '/test',
      }, '更新列表');
      db.change((d) => d['rows'].first['actual'] = '保密下一句');
      tester.view.physicalSize = const Size(930, 570);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final requests = <String>[];
      const secret = 'not-a-real-secret';
      await tester.pumpWidget(
        Turncast(
          testHome: home,
          requester:
              (
                config,
                key,
                prompt, {
                nativeMode = false,
                timeout = const Duration(seconds: 60),
              }) async {
                expect(config.wire, Wire.chat);
                expect(config.model, 'test-chat');
                expect(key, secret);
                requests.add(prompt);
                return '加一个搜索框。';
              },
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        if (f.hitTestable().evaluate().isEmpty) {
          await tester.ensureVisible(f);
          await tester.pumpAndSettle();
        }
        await tester.tap(f);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      Finder field(String name) => find.byKey(ValueKey(name));
      Future<void> edit(String name, String text) async {
        await tester.enterText(field(name), text);
        await tester.pumpAndSettle();
      }

      await tap(find.text('模型设置'));
      await tap(field('接口协议'));
      await tap(find.text('OpenAI Chat Completions').last);
      await edit('模型 ID', 'test-chat');
      await edit('API Key', secret);
      await edit('API 基础地址', 'https://llm.example/v1');
      await tap(field('接口协议'));
      await tap(find.text('Anthropic Messages').last);
      expect(
        find.text('POST  https://llm.example/v1/messages'),
        findsOneWidget,
      );
      await tap(field('接口协议'));
      await tap(find.text('OpenAI Chat Completions').last);
      expect(
        tester.widget<TextField>(field('API Key')).controller!.text,
        isEmpty,
      );
      await edit('API Key', secret);
      await tap(find.text('测试连接'));
      expect(requests, [probePrompt]);
      expect(find.textContaining('连接成功'), findsOneWidget);
      await tap(find.text('保存设置'));
      await tap(find.text('查看模型对比'));
      await tap(find.text('选择并对比'));
      expect(find.text('确认模型对比'), findsOneWidget);
      expect(
        find.text('POST  https://llm.example/v1/chat/completions'),
        findsOneWidget,
      );
      final preview = tester
          .widgetList<SelectableText>(find.byType(SelectableText))
          .map((v) => v.data ?? '')
          .firstWhere((s) => s.contains(taskInstruction));
      expect(preview, contains('更新列表'));
      expect(preview, isNot(contains('保密下一句')));
      await tap(find.text('取消'));
      expect(requests, hasLength(1));
      expect(db.read()['rows'].first['cloud'], isNull);
      await tap(find.text('选择并对比'));
      await tap(find.text('发送并预测'));
      expect(requests, [probePrompt, preview]);
      final saved = db.read()['rows'].first;
      expect(saved['cloud'], '加一个搜索框。');
      expect(saved['cloudMeta']['model'], 'test-chat');
      expect(db.file.readAsStringSync(), isNot(contains(secret)));
      await tap(find.text('更换模型'));
      await tap(find.text('忘记密钥'));
      await tap(find.text('取消'));
      await tap(find.text('再次对比'));
      await tap(find.text('发送并预测'));
      expect(find.textContaining('请输入该地址'), findsOneWidget);
      expect(requests, hasLength(2));
    },
  );
}
