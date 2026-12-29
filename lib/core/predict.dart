import 'dart:math';
import 'registry.dart';

String clip(String s, int limit) =>
    s.length <= limit ? s : '${String.fromCharCodes(s.runes.take(limit - 1))}…';
String cleanText(String s) {
  if (RegExp(
    r'BEGIN [A-Z ]*PRIVATE KEY|api[ _-]?key\s*[:=]|authorization\s*:|bearer\s+[\w.-]+|sk-[a-z0-9_-]{12}|gh[pousr]_|password\s*[:=]|凭据[:：]|密钥[:：]|密码[:：]|<environment_context>|<instructions>|<developer>|<subagent|# AGENTS\.md',
    caseSensitive: false,
  ).hasMatch(s)) {
    return '';
  }
  return clip(
    s.trim().replaceAll(
      RegExp(
        r'https?://[^\s)]+|/(Users|private|var|tmp)/[^\s)]+|[\w.+-]+@[\w.-]+\.\w+|[a-zA-Z0-9_=-]{38,}',
      ),
      '[…]',
    ),
    1100,
  );
}

const _classes = [
  '推送|push|合并|主线|发布',
  '测试|通过|验证|验收|构建',
  '界面|设计|图标|主题|颜色|样式|布局',
  '手机|真机|安装|iphone|模拟器',
  '报错|失败|阻塞|异常|无法',
  '评审|检查|分析|原因|评估|建议|计划|方案',
  '清理|占用|空间|缓存',
  '性能|优化|耗时|卡顿',
  '已.{0,6}(完成|实现|修复|调整|修改)|改好',
  '工作树|worktree|分支',
  '数据库|迁移|索引',
  '预览|截图|效果图',
  '未提交|尚未提交|未推送|未合并',
  '提交|commit',
];
Set<String> features(String s) {
  final v = s.toLowerCase();
  final out = <String>{};
  for (final m in RegExp(r'[a-z][a-z0-9_+-]+|[一-鿿]+').allMatches(v)) {
    final w = m[0]!;
    if (w.codeUnitAt(0) < 128) {
      out.add(w);
      continue;
    }
    for (int i = 1; i < w.length; i++) {
      out.add(w.substring(i - 1, i + 1));
    }
  }
  for (int i = 0; i < _classes.length; i++) {
    if (RegExp(_classes[i]).hasMatch(v)) out.add('#$i');
  }
  return out;
}

double similarity(Set<String> a, Set<String> b) {
  double weight(String word) => word.startsWith('#') ? 7 : 1;
  double norm(Set<String> x) => x.fold(0.0, (v, w) => v + weight(w));
  return norm(a.intersection(b)) / sqrt(max(1, norm(a) * norm(b)));
}

List<Json> retrieve(Json current, List<Json> records) {
  final query = features('${current["prompt"]} ${current["answer"]}');
  final candidates = <Json>[];
  for (final r in records) {
    final reply = r['actual'];
    if (r['agent'] != current['agent'] ||
        r['session'] == current['session'] ||
        reply is! String ||
        reply.isEmpty ||
        reply.length > 200 ||
        r['actualAt'] >= current['time']) {
      continue;
    }
    final score = similarity(query, features('${r["prompt"]} ${r["answer"]}'));
    if (score < .15) continue;
    candidates.add({
      'ref': r['id'],
      'session': r['session'],
      'score': score + (current['cwd'] == r['cwd'] ? .045 : 0),
      'user': clip(r['prompt'], 225),
      'answer': clip(r['answer'], 250),
      'next': reply,
      'time': r['actualAt'],
    });
  }
  candidates.sort((a, b) => (b['score'] as double).compareTo(a['score']));
  final seen = <String>{};
  return candidates.where((v) => seen.add(v['session'])).take(5).toList();
}

String coldStart(String prompt, String answer) {
  bool has(String s) => RegExp(s, caseSensitive: false).hasMatch(answer);
  if (has('失败|未通过|阻塞|报错|无法|异常|error:|failed') &&
      !has('无异常|无报错|无阻塞|0 failed|已解决|已修复')) {
    final err = RegExp(
      r'[A-Za-z]+(?:Error|Exception)\b',
    ).firstMatch(answer)?[0];
    return '先定位${err ?? "失败"}的原因，修复后再跑一次验证。';
  }
  if (has('已.{0,12}(推送|合入主线|合并到主线)|pushed to') && !has('未推送|还没推送')) {
    return has('worktree|工作树') ? '确认已经合并，然后清理当前 worktree。' : '检查一下远端 CI 的结果。';
  }
  if (has('已.{0,8}安装|已装到')) return '打开应用，验证一下刚才改动的实际效果。';
  if (has('已.{0,8}(清理|释放)')) return '再检查一下还有哪些可以清理，代码和测试记录保留。';
  if (has('已.{0,10}(修复|实现|完成|修改|调整|改好)|测试.*通过|tests passed|未提交') &&
      !has('尚未实现|还未实现|未修改代码|未做修改')) {
    if (has('未验证|还没验证|尚未验证|未运行测试|未测试')) return '把相关测试跑一下，确认有没有回归。';
    if (has('真机|iphone|ios') && has('界面|输入|按钮|页面|布局')) return '安装到真机，我看看实际效果。';
    if (has('测试.*通过|验证.*通过|全部通过|未提交|未推送|tests passed')) return '主线提交推送';
    return '实际跑一下，验证刚才的改动。';
  }
  if (has('设计稿|效果图|配色|预览图')) return '按照这版设计实现，然后打开看看实际效果。';
  if (has('根因|原因是|定位到|问题在')) return '按照这个方向修复，补上回归测试。';
  if (has('方案|建议|可以先|计划|第一步')) return '按这个方案实现，完成后跑一下验证。';
  if (has('性能|耗时|优化')) return '用同一组数据实测一下，看看优化前后的差异。';
  if (has('提交|commit')) return '检查一下还有哪些改动没有推送。';
  if (prompt.contains('为什么')) return '具体怎么改？先梳理一下方案。';
  return '继续，验证一下实际效果。';
}

void predict(Json row, List<Json> records) {
  final similar = retrieve(row, records);
  row['examples'] = similar;
  final scores = <String, double>{};
  for (final hit in similar) {
    final key = hit['next'] as String;
    scores[key] = (scores[key] ?? 0) + (hit['score'] as double);
  }
  final best = scores.keys.fold<String>(
    '',
    (s, k) => scores[k]! > (scores[s] ?? 0) ? k : s,
  );
  final useHistory = best.isNotEmpty && scores[best]! >= .56;
  row['engine'] = useHistory ? '动态记忆' : '本地规则';
  row['suggestion'] = useHistory
      ? best
      : coldStart(row['prompt'], row['answer']);
}
