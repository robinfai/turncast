import 'dart:convert';
import 'dart:io';
import 'registry.dart';
import 'dynamic.dart';
import 'thread.dart';

// Pairs are indexed only from adjacent, completed root turns. Store minimal
// excerpts rather than copying session logs, outputs or full transcripts.
final _risk = RegExp(
  r'password|cookie|bearer|authorization[: ]|oauth|[a-z]+_key|private.key|api[ -]?key|sk-[a-z0-9]|access.?token|credential|secret|[a-z0-9_=-]{31,}|[0-9]{7,}|账号|凭证|密钥|身份证|电话号码|手机号|家庭住址|生日|工资|收入|婚姻|老婆|女朋友|男朋友|面试|应聘|简历|邮箱|合同|付款|报销|病历|诊断书|解密|密码|破解|访问令牌|隐私信息|人事|病情|AGENTS\.md|# Response annotations|system prompt|开发者指令|系统提示词|<image|<skill|# Context from my IDE|# My request for Codex|内网|公司|机密|客户|提权|漏洞|攻击|入侵|逆向|爬虫|注入|密文|加密算法|ssh |\.env\b|账户|财务|医保|商业秘密|投标|团建|企业|敏感数据|登录态|员工|诈骗|工号|加密|儿童|学校|我家|亲属|家庭|爸爸|妈妈|父亲|女儿|小朋友|小孩|位置定位|报警|诊疗|药物|患者|保密|人脸|签证|税率|个人信息|验证码|住址|收入|银行卡|持仓|私人|住院|相亲|护照|财产|网关|身[份分]证|<[^>]*context>|<subagent|<response-annotations',
  caseSensitive: false,
);
final _chinese = RegExp('[一-鿿]');
bool _usableUser(String s) =>
    s.isNotEmpty &&
    s.runes.length <= 600 &&
    !RegExp(r'^[<{\[#]|\[(配图|界面内容|链接)\]').hasMatch(s) &&
    _chinese.hasMatch(s);

List<Json> extractMemories(List<Json> turns) {
  final result = <Json>[];
  for (int i = 1; i < turns.length; i++) {
    final s = turns[i - 1], n = turns[i];
    if (s['memoryEligible'] != true ||
        n['memoryEligible'] != true ||
        s['session'] != n['session'] ||
        s['sequence'] + 1 != n['sequence']) {
      continue;
    }
    final start = DateTime.tryParse(s['started'] ?? ''),
        userAt = DateTime.tryParse(s['seen'] ?? ''),
        finish = DateTime.tryParse(s['finished'] ?? ''),
        nextStart = DateTime.tryParse(n['started'] ?? ''),
        available = DateTime.tryParse(n['finished'] ?? ''),
        nextAt = DateTime.tryParse(n['seen'] ?? '');
    if (start == null ||
        userAt == null ||
        finish == null ||
        nextStart == null ||
        nextAt == null ||
        available == null ||
        available.isBefore(nextAt) ||
        start.isAfter(userAt) ||
        userAt.isAfter(finish) ||
        !finish.isBefore(nextStart) ||
        nextStart.isAfter(nextAt) ||
        nextAt.difference(finish) > const Duration(hours: 12)) {
      continue;
    }
    final String u = s['prompt'], a = s['answer'], z = n['prompt'];
    if (!_usableUser(u) ||
        !_usableUser(z) ||
        z.runes.length > 300 ||
        a.runes.length < 15 ||
        a.runes.length > 6500 ||
        !_chinese.hasMatch(a) ||
        [u, a, z].any(_risk.hasMatch)) {
      continue;
    }
    result.add({
      'thread': s['session'],
      'source': s['turn'],
      'next': n['turn'],
      'project': projectTag(s['cwd']),
      'finished': s['finished'],
      'seen': n['seen'],
      'available': n['finished'],
      'user': compactMemory(u, 225),
      'assistant': compactMemory(a, 345),
      'actual_next_user': z,
    });
  }
  return result;
}

final _filename = RegExp(
  r'^rollout-.*-([0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12})\.jsonl(?:\.zst)?$',
);
File memoryFile(String home) => File('${libraryPath(home)}/memory-v1.json');
List<Json> indexedPool(Json cache) => [
  for (final entry in (cache['files'] as Json).values)
    ...(entry['rows'] as List).cast<Json>(),
];

Future<Json> refreshIndex(String home, {File? destination}) async {
  final cache = destination ?? memoryFile(home);
  noLink(cache.parent.path);
  noLink(cache.path);
  Json old = {};
  if (cache.existsSync()) {
    try {
      old = jsonDecode(await cache.readAsString())['files'] as Json;
    } on FormatException {
      old = {};
    }
  }
  final files = <String, dynamic>{};
  int updated = 0, errors = 0;
  bool found = false;
  for (final name in ['sessions', 'archived_sessions']) {
    final dir = Directory('$home/.codex/$name');
    if (!dir.existsSync()) continue;
    found = true;
    noLink(dir.path);
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final id = _filename.firstMatch(entity.uri.pathSegments.last)?[1];
      if (id == null || files.containsKey(id)) continue;
      try {
        final stat = entity.statSync();
        final token = 'v2/${stat.size}/${stat.modified.microsecondsSinceEpoch}';
        if (old[id]?['version'] == token) {
          files[id] = old[id];
          continue;
        }
        if (!entity.resolveSymbolicLinksSync().startsWith(
          '${dir.resolveSymbolicLinksSync()}/',
        )) {
          continue;
        }
        final rows = await readCodexFile(entity, id, memory: true);
        files[id] = {'version': token, 'rows': extractMemories(rows)};
        updated++;
      } on Exception {
        errors++;
      }
    }
  }
  if (!found) throw const FormatException('尚未授权读取 .codex 会话目录');
  final result = {'files': files, 'updated': updated, 'errors': errors};
  if (updated > 0 || files.length != old.length || !cache.existsSync()) {
    cache.parent.createSync(recursive: true);
    atomicWrite(cache, result);
  }
  return result;
}
