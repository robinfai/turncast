import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'predict.dart';
import 'registry.dart';
import 'zstd.dart';
import 'visible.dart';
import 'snapshot.dart';
import 'mode.dart';

String threadId(String input) {
  final matches = RegExp(
    r'(?:^|[\s(<])codex://threads/([0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12})/?(?=$|[)>\s?#])',
    caseSensitive: false,
  ).allMatches(input.trim()).toList();
  if (matches.length != 1) {
    throw const FormatException('请粘贴一条 Codex 会话链接或包含它的 Markdown 链接。');
  }
  return matches.single[1]!.toLowerCase();
}

Future<File> resolveThread(String home, String id) async {
  for (final root in ['sessions', 'archived_sessions']) {
    final dir = Directory('$home/.codex/$root');
    if (!dir.existsSync()) continue;
    noLink(dir.path);
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (!name.startsWith('rollout-') ||
          (!name.endsWith('-$id.jsonl') && !name.endsWith('-$id.jsonl.zst'))) {
        continue;
      }
      if (entity.resolveSymbolicLinksSync().startsWith(
        '${dir.resolveSymbolicLinksSync()}/',
      )) {
        return entity;
      }
    }
  }
  throw const FormatException('没有找到这个会话。请检查链接、当前账户与本机的 Codex 历史记录。');
}

Future<List<Json>> readThread(String home, String link) async {
  final id = threadId(link);
  return readCodexFile(await resolveThread(home, id), id);
}

Future<List<Json>> readCodexFile(
  File file,
  String id, {
  bool memory = false,
  bool ordered = false,
  String? through,
}) async {
  final stream = file.path.endsWith('.zst')
      ? decompress(file)
      : file.openRead();
  final rows = <Json>[];
  String? turn;
  bool verifiedRoot = false;
  String cwd = '', prompt = '', answer = '';
  bool submitted = false, nonText = false, skipped = false;
  String? seen, started;
  List<String> users = [];
  List<Json> timeline = [];
  bool hasFinal = false;
  void assistant(String text, String phase) {
    if (phase == 'final_answer') {
      answer = text;
      hasFinal = text.isNotEmpty;
    }
    if (ordered && text.isNotEmpty) {
      timeline.add({'role': 'assistant', 'content': text});
    }
  }

  String visible(String raw) => visibleText(raw, memory: memory);
  int sequence = 0;
  await for (final line
      in stream
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())) {
    if (line.length > 600000 ||
        (!line.contains('"event_msg"') && !line.contains('"session_meta"'))) {
      continue;
    }
    if (!line.contains('"session_meta"') &&
        !line.contains('"task_started"') &&
        !line.contains('"task_complete"') &&
        !line.contains('"turn_aborted"') &&
        !line.contains('"user_message"') &&
        !line.contains('"UserMessage"') &&
        !(ordered &&
            (line.contains('"AgentMessage"') ||
                line.contains('"agent_message"'))) &&
        (memory || !line.contains('"final_answer"'))) {
      continue;
    }
    dynamic event;
    try {
      event = jsonDecode(line);
    } on FormatException {
      continue;
    }
    if (event is! Json || event['payload'] is! Json) continue;
    final v = event['payload'] as Json;
    if (event['type'] == 'session_meta') {
      if (v['id'] != null && v['id'] != id) {
        throw const FormatException('会话标识与文件内容不一致。');
      }
      if (memory &&
          (v['parent_thread_id'] != null ||
              v['forked_from_id'] != null ||
              !const {'vscode', 'cli'}.contains(v['source']))) {
        return [];
      }
      verifiedRoot = v['id'] == id;
      cwd = v['cwd']?.toString() ?? '';
      continue;
    }
    if (event['type'] != 'event_msg') continue;
    switch (v['type']) {
      case 'task_started':
        sequence++;
        users = [];
        timeline = [];
        hasFinal = false;
        started = event['timestamp'];
        seen = null;
        skipped = false;
        nonText = false;
        turn = v['turn_id'];
        prompt = '';
        answer = '';
        submitted = false;
      case 'turn_aborted':
        turn = null;
      case 'user_message':
        nonText = true;
        if (!submitted && v['message'] is String) {
          prompt = visible(v['message']);
          seen = event['timestamp'];
        }
      case 'item_completed':
        final item = v['item'];
        // Modern rollouts log public progress separately from final answers.
        if (ordered &&
            item is Json &&
            item['type'] == 'AgentMessage' &&
            item['content'] is List &&
            const {'commentary', 'final_answer'}.contains(item['phase'])) {
          final text = (item['content'] as List)
              .whereType<Json>()
              .where(
                (b) =>
                    const {'Text', 'text'}.contains(b['type']) &&
                    b['text'] is String,
              )
              .map((b) => b['text'])
              .join('\n');
          assistant(visible(text), item['phase']);
          continue;
        }
        if (item is! Json ||
            item['type'] != 'UserMessage' ||
            item['content'] is! List) {
          continue;
        }
        nonText =
            nonText ||
            (item['content'] as List).any(
              (b) => b is! Json || b['type'] != 'text' || b['text'] is! String,
            );
        final user = visible(
          (item['content'] as List)
              .whereType<Json>()
              .where((b) => b['type'] == 'text')
              .map((b) => b['text'])
              .join('\n'),
        );
        if (user.isNotEmpty) {
          users.add(user);
          if (ordered) timeline.add({'role': 'user', 'content': user});
          seen = event['timestamp'];
          prompt = submitted ? clip('$prompt\n$user', 12000) : user;
          submitted = true;
        } else {
          skipped = true;
        }
      case 'agent_message':
        if ((v['phase'] == 'final_answer' ||
                ordered && v['phase'] == 'commentary') &&
            v['message'] is String) {
          final text = visible(v['message']);
          if (!ordered ||
              timeline.lastOrNull?['content'] != text ||
              timeline.lastOrNull?['role'] != 'assistant') {
            assistant(text, v['phase']);
          }
        }
      case 'task_complete':
        if (turn == null || turn != v['turn_id']) continue;
        final completed = DateTime.tryParse(event['timestamp'] ?? '');
        if (v['last_agent_message'] is String) {
          answer = visible(v['last_agent_message']);
        }
        if (ordered) {
          if (!submitted && prompt.isNotEmpty) {
            timeline.insert(0, {'role': 'user', 'content': prompt});
          }
          if (answer.isNotEmpty &&
              (!hasFinal || timeline.lastOrNull?['content'] != answer)) {
            timeline.add({'role': 'assistant', 'content': answer});
          }
        }
        if (completed != null && answer.isNotEmpty) {
          rows.add({
            'session': id,
            'turn': turn,
            'cwd': cwd,
            'prompt': prompt,
            'answer': answer,
            'time': completed.millisecondsSinceEpoch,
            'index': rows.length + 1,
            'sequence': sequence,
            if (ordered) 'timeline': timeline,
            'users': users.isNotEmpty ? users : [if (prompt.isNotEmpty) prompt],
            'started': started,
            'seen': seen,
            'finished': event['timestamp'],
            'memoryEligible':
                submitted && !nonText && !skipped && users.length == 1,
            'noUser': !submitted && !skipped && prompt.isEmpty,
          });
        }
        if (through != null && turn == through) break;
        turn = null;
    }
    if (through != null && rows.lastOrNull?['turn'] == through) break;
  }
  if (memory) return verifiedRoot ? rows : [];
  if (rows.isEmpty) throw const FormatException('未找到有可见回复的已完成回合。');
  return rows;
}

/// Only the selected turn and its prefix reach this function.
Json predictAt(
  List<Json> prefix,
  List<Json> local, {
  PredictionMode mode = PredictionMode.enhanced,
}) {
  final last = prefix.last;
  final before = prefix.sublist(max(0, prefix.length - 8), prefix.length - 1);
  final prior = [
    for (final m in before) {'user': m['prompt'], 'assistant': m['answer']},
  ];
  final scope = mode == PredictionMode.native ? 'native-link' : 'link';
  final id = sha256
      .convert(utf8.encode('$scope:${last["session"]}:${last["turn"]}'))
      .toString();
  final r = <String, dynamic>{
    ...last,
    'agent': 'codex',
    'source': 'link',
    'mode': mode.name,
    'id': id,
    'prior': prior,
    'savedAt': DateTime.now().millisecondsSinceEpoch,
  };
  predict(
    r,
    mode == PredictionMode.native
        ? []
        : local.where((m) => m['source'] != 'link').toList(),
  );
  // Look for a recurring pattern strictly inside this prefix, never after it.
  final now = features('${last['prompt']} ${last['answer']}');
  double best = .58;
  String candidate = '', why = '';
  for (int n = 0; n < before.length; n++) {
    final h = before[n];
    final next = n + 1 < before.length ? before[n + 1] : last;
    final follow = next['prompt'] as String;
    if (h['sequence'] != null && next['sequence'] != h['sequence'] + 1) {
      continue;
    }
    if (follow.isEmpty || follow.length > 150 || next['time'] > last['time']) {
      continue;
    }
    final score = similarity(now, features('${h['prompt']} ${h['answer']}'));
    if (score > best) {
      candidate = follow;
      best = score;
      why = '第 ${h['index']} 轮出现过相似的任务和回复，参考了你当时紧接着的输入。';
    }
  }
  if (candidate.isNotEmpty) {
    r['suggestion'] = candidate;
    r['engine'] = '会话内记忆';
    r['reason'] = why;
  } else if (r['engine'] == '动态记忆') {
    r['reason'] = '参考了预测时点之前其他会话中相似任务的实际后续输入。';
  } else {
    final allPrompts = prefix.reversed
        .take(8)
        .map((e) => e['prompt'])
        .join(' ');
    final reply = last['answer'] as String;
    final workflow = RegExp('提交|推送|主线').allMatches(allPrompts).length;
    if (workflow >= 2 &&
        RegExp('已完成|已修复|验证通过').hasMatch(reply) &&
        !RegExp('已推送|未通过|失败').hasMatch(reply)) {
      r['suggestion'] = '主线提交推送';
      r['reason'] = '前文多次要求提交或推送，本轮已报告完成，倾向于进入提交阶段。';
    } else if (RegExp('对比|比较|验证|复现').hasMatch(allPrompts) &&
        RegExp('命中率|百分点|准确率|召回率|耗时降低|样本|试验结果|回测结果').hasMatch(reply)) {
      final metric = RegExp('命中率|召回率|准确率|耗时|成功率').firstMatch(reply)?[0] ?? '结果';
      final subject =
          RegExp('会话|图片|日志|数据集|设备|文件|任务').firstMatch(allPrompts)?[0] ?? '样本';
      r['suggestion'] = '换一批没测过的$subject再验证一下，看看$metric是否稳定。';
      r['reason'] = '前文要求实测对比，当前回复给出了样本结果，下一步可能会要求换样本复核。';
    } else if (RegExp('实际效果|截图|设计稿|界面').hasMatch(allPrompts) &&
        RegExp('已完成|已实现|已调整').hasMatch(reply) &&
        !reply.contains('截图')) {
      r['suggestion'] = '运行一下，截图看看实际效果。';
      r['reason'] = '前文关注界面效果，本轮已实现改动，还没有给出截图。';
    } else {
      r['reason'] = '没有高相似度的历史后续输入，依照本轮回复中的任务阶段给出本地建议。';
    }
  }
  return r;
}

void saveAnalysis(Json doc, Json result) {
  final rows = doc.putIfAbsent('links', () => <dynamic>[]) as List;
  final old = rows.where((r) => r['id'] == result['id']).firstOrNull;
  // Re-opening a link or cancelling a new request must not erase a prior model result.
  if (old?['primaryModel'] != null && result['primaryModel'] == null) {
    old['savedAt'] = result['savedAt'];
    return;
  }
  if (old != null && result['primaryModel'] != null) {
    archiveForecast(old);
    if (old['previousForecasts'] != null) {
      result['previousForecasts'] = old['previousForecasts'];
    }
  }
  if (old?['cloud'] != null) {
    result['cloud'] = old['cloud'];
    for (final key in ['cloudMeta', 'previousModels']) {
      if (old?[key] != null) result[key] = old[key];
    }
  }
  if (old?['suggestion'] == result['suggestion']) {
    for (final key in ['review', 'preference']) {
      if (old?[key] != null) result[key] = old[key];
    }
  }
  rows.removeWhere((r) => r['id'] == result['id']);
  rows.insert(0, result);
  if (rows.length > 30) rows.length = 30;
}

/// This is invoked after a forecast, and the result is never passed to a model.
String? nextInput(List<Json> turns, String turnId) {
  final i = turns.indexWhere((r) => r['turn'] == turnId);
  if (i < 0 || i + 1 >= turns.length) return null;
  final a = turns[i], b = turns[i + 1];
  if (a['sequence'] == null ||
      a['sequence'] + 1 != b['sequence'] ||
      b['prompt'] == '') {
    return null;
  }
  return b['prompt'];
}

Future<String?> lookupActual(List<String> args) async {
  final turns = await readThread(args.first, 'codex://threads/${args[1]}');
  return nextInput(turns, args[2]);
}
