import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:turncast/core/diff.dart';
import 'package:turncast/core/history.dart';
import 'package:turncast/core/registry.dart';
import 'package:turncast/main.dart';
import 'package:turncast/remote.dart';

void main() {
  test('Highlights preserve mixed-language input, whitespace and emoji', () {
    const actual = '修复 UI 🚀，再跑一遍。\n';
    final diff = alignWords('修复 UI 🚀。', actual);
    expect(diff.map((v) => v.text).join(), actual);
    expect(diff.where((v) => v.shared).first.text, '修复 UI 🚀');
    expect(diff.where((v) => !v.shared).first.text, contains('再跑一遍'));
  });
  for (final width in [930.0, 1360.0]) {
    testWidgets(
      'Review, tabs, local-only feedback, filters and theme at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, width < 1000 ? 570 : 850);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final temp = Directory.systemTemp.createTempSync('turncast-neon');
        addTearDown(() => temp.deleteSync(recursive: true));
        final home = temp.resolveSymbolicLinksSync();
        final db = History(libraryPath(home));
        for (final a in Agent.values) {
          Registry(home, a).setInstalled(true);
          db.mark(a, true);
          for (final i in [1, 2]) {
            db.record(
              a,
              {
                'session_id': '${a.name}-01234567890-1234567890',
                'turn_id': 'id-$i',
                if (i == 2) '_previousTurn': 'id-1',
                'hook_event_name': 'Stop',
                'cwd': '/test/${a.name}-client',
                'last_assistant_message': '### 已完成\n**测试通过**。',
              },
              i == 1 ? '调整 UI' : '请跑一下 UI 回归测试',
              now: (a.index + 1) * 1000 + i,
            );
          }
        }
        db.change((d) => d['rows'][1]['cloud'] = '再检查一次。');
        await tester.pumpWidget(Turncast(testHome: home));
        await tester.pumpAndSettle();
        Future<void> tap(Finder f) async {
          if (f.hitTestable().evaluate().isEmpty) {
            await tester.ensureVisible(f.first);
          }
          await tester.pumpAndSettle();
          await tester.tap(f.first);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        await tap(find.byTooltip('切换深色'));
        expect(find.byTooltip('切换浅色'), findsOneWidget);
        await tap(find.text('已核对 2'));
        await tap(find.text('方向一致'));
        final row = db.read()['rows'][1] as Json;
        expect(row['review'], '方向一致');
        expect(remoteData(row), isNot(contains(row['actual'])));
        expect(remoteData(row), isNot(contains('方向一致')));
        await tap(find.text('关闭差异高亮'));
        expect(find.text('显示差异高亮'), findsOneWidget);
        await tap(find.text('查看模型对比'));
        expect(find.text('DeepSeek 4.1 Flash'), findsOneWidget);
        await tap(find.text('标记更佳').last);
        expect(db.read()['rows'][1]['preference'], 'cloud');
        await tap(find.text('会话与事件'));
        expect(find.text('记录元数据'), findsOneWidget);
        await tap(find.text('相似历史'));
        expect(find.text('暂无相似历史'), findsOneWidget);
        await tap(find.text('原对话上下文'));
        await tap(find.text('重置'));
        await tester.drag(find.text('全部 Agent'), const Offset(0, -150));
        await tester.pumpAndSettle();
        await tap(find.byKey(const ValueKey('project-/test/codex-client')));
        await tester.drag(find.text('全部 Agent'), const Offset(0, 150));
        await tester.pumpAndSettle();
        expect(find.text('已核对 1'), findsOneWidget);
        await tap(find.text('Hook 管理'));
        await tap(find.text('查看配置').first);
        expect(find.text('复制命令'), findsOneWidget);
        await tap(find.text('检查配置'));
        await tap(find.byTooltip('切换浅色'));
        await tester.drag(find.text('Hook 管理'), const Offset(0, 150));
        await tester.pumpAndSettle();
        await tap(find.text('预测记录'));
        expect(find.text('已核对 2'), findsOneWidget);
      },
    );
  }
}
