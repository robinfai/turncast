import 'dart:io';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'registry.dart';
import 'predict.dart';
import 'mode.dart';
import 'snapshot.dart';

class History {
  final String path;
  History(this.path);
  File get file => File('$path/turncast.json');
  Json read() {
    noLink(path);
    noLink(file.path);
    if (!file.existsSync()) {
      return {'version': 1, 'agents': <String, dynamic>{}, 'rows': <dynamic>[]};
    }
    final doc = jsonDecode(file.readAsStringSync());
    if (doc is! Json ||
        doc['version'] != 1 ||
        doc['rows'] is! List ||
        doc['agents'] is! Json) {
      throw const FormatException('记录文件无法识别');
    }
    return doc;
  }

  void change(void Function(Json) edit) {
    noLink(path);
    Directory(path).createSync(recursive: true);
    final lockFile = File('$path/.lock');
    noLink(lockFile.path);
    final lock = lockFile.openSync(mode: FileMode.append);
    try {
      lock.lockSync(FileLock.blockingExclusive);
      final doc = read();
      edit(doc);
      compactSnapshots(doc);
      atomicWrite(file, doc);
    } finally {
      lock.closeSync();
    }
  }

  static Json state(Json doc, Agent a) =>
      doc['agents'].putIfAbsent(a.name, () => <String, dynamic>{});
  void mark(Agent a, bool installed) => change((d) {
    final s = state(d, a);
    if (s['installed'] != installed) {
      s['last'] = null;
      s['paused'] = false;
    }
    s['installed'] = installed;
    if (!installed) s.remove('deepSeekSince');
  });
  void pause(Agent a, bool value) =>
      change((d) => state(d, a)['paused'] = value);
  void clear() => change((d) {
    d['rows'] = [];
    d['links'] = [];
  });
  void setAutomatic(bool enabled, {PredictionMode? mode}) => change((doc) {
    final s = state(doc, Agent.codex);
    if (mode != null) s['mode'] = mode.name;
    // Changing the scope of future requests invalidates queued and in-flight jobs.
    for (final row in (doc['rows'] as List).cast<Json>()) {
      if (row['agent'] == 'codex' &&
          const {
            'queued',
            'preparing',
            'needsKey',
            'sending',
          }.contains(row['job'])) {
        row['job'] = 'cancelled';
      }
    }
    if (enabled) {
      s['deepSeekSince'] = DateTime.now().millisecondsSinceEpoch;
    } else {
      s.remove('deepSeekSince');
    }
  });
  String? record(
    Agent a,
    Json packet,
    String prompt, {
    int? now,
    bool queue = false,
  }) {
    final id = packet['session_id'], answer = packet['last_assistant_message'];
    if (packet['hook_event_name'] != 'Stop' ||
        packet['stop_hook_active'] == true ||
        id is! String ||
        id.isEmpty ||
        id.length > 160 ||
        answer is! String ||
        answer.trim().isEmpty) {
      return null;
    }
    String? pending;
    final t = now ?? DateTime.now().millisecondsSinceEpoch;
    final turn =
        packet['turn_id'] ??
        packet['last_assistant_message_id'] ??
        packet['transcriptSize'] ??
        '$answer|$prompt';
    final hash = sha256
        .convert(utf8.encode(jsonEncode([a.name, id, turn])))
        .toString();
    final row = <String, dynamic>{
      'id': hash,
      'session': id,
      'agent': a.name,
      'time': t,
      'cwd': clip(packet['cwd']?.toString() ?? '', 512),
      'turn': packet['turn_id']?.toString() ?? '',
      'answer': cleanText(answer),
      'prompt': cleanText(prompt),
    };
    change((d) {
      final status = state(d, a);
      if (status['installed'] == false || status['paused'] == true) return;
      final rows = d['rows'] as List;
      if (rows.any((r) => r['id'] == hash)) return;
      status['installed'] = true;
      status['last'] = t;
      final prev = rows
          .cast<Json>()
          .where((r) => r['agent'] == a.name && r['session'] == id)
          .firstOrNull;
      if (prev != null && prev['time'] < t && prev['actual'] == null) {
        // Never bridge a missed Stop, an aborted turn or a truncated tail.
        final adjacent =
            a != Agent.codex ||
            (prev['turn'] != '' && prev['turn'] == packet['_previousTurn']);
        if (adjacent && row['prompt'] != '') {
          prev['actual'] = row['prompt'];
          prev['actualTurn'] = row['turn'];
          final seen = packet['_userAt'];
          prev['actualAt'] = seen is int && seen > prev['time'] && seen <= t
              ? seen
              : t;
          prev['recordedAt'] = t;
        } else {
          prev['unverifiedNext'] = true;
        }
        if (const {
          'queued',
          'preparing',
          'needsKey',
          'sending',
        }.contains(prev['job'])) {
          prev['job'] = 'cancelled';
        }
      }
      if (row['answer'] == '') {
        row.addAll({'engine': '隐私过滤', 'suggestion': '', 'examples': []});
      } else {
        if (a == Agent.codex) row['mode'] = PredictionMode.of(status).name;
        predict(row, isNative(row) ? [] : rows.cast<Json>());
        if (queue &&
            a == Agent.codex &&
            row['turn'] != '' &&
            status['deepSeekSince'] is int &&
            t > status['deepSeekSince']) {
          row['job'] = 'queued';
          row['consent'] = status['deepSeekSince'];
          pending = hash;
        }
      }
      rows.insert(0, row);
      if (rows.length > 300) rows.length = 300;
    });
    return pending;
  }
}

// Read only the visible user message of the current turn from a known transcript.
// Never include model internals, tool events or generic response_item payloads.
String currentPrompt(String home, Agent a, Json packet) {
  packet.remove('_previousTurn');
  packet.remove('_userAt');
  try {
    final sid = packet['session_id'];
    final p = packet['transcript_path'];
    if (p is! String ||
        sid is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{4,150}$').hasMatch(sid)) {
      return '';
    }
    final root = a == Agent.codex
        ? '$home/.codex/sessions/'
        : '$home/.claude/projects/';
    if (!p.startsWith(root) ||
        !p.endsWith('$sid.jsonl') ||
        !File(p).resolveSymbolicLinksSync().startsWith(root)) {
      return '';
    }
    final file = File(p).openSync();
    late String tail;
    try {
      final n = file.lengthSync();
      if (a == Agent.claude) packet['transcriptSize'] = n;
      if (n > 2097152) file.setPositionSync(n - 2097152);
      tail = utf8.decode(file.readSync(2097152), allowMalformed: true);
    } finally {
      file.closeSync();
    }
    String prompt = '';
    bool match = false;
    String? lastCompleted;
    String? active;
    bool submitted = false;
    for (final line in const LineSplitter().convert(tail)) {
      if (line.length > 128000 || line.isEmpty) continue;
      dynamic msg;
      try {
        msg = jsonDecode(line);
      } on FormatException {
        continue;
      }
      if (msg is! Json) continue;
      if (a == Agent.codex) {
        if (msg['type'] != 'event_msg' || msg['payload'] is! Json) continue;
        final v = msg['payload'];
        if (v['type'] == 'task_started') {
          active = v['turn_id'];
          match =
              packet['turn_id'] != null && packet['turn_id'] == v['turn_id'];
          packet['_previousTurn'] = match ? lastCompleted : null;
          packet.remove('_userAt');
          lastCompleted = null;
          submitted = false;
          prompt = '';
          continue;
        }
        if (v['type'] == 'turn_aborted') {
          active = null;
          lastCompleted = null;
          match = false;
          prompt = '';
          continue;
        }
        if (v['type'] == 'task_complete' && v['turn_id'] == active) {
          lastCompleted = active;
          continue;
        }
        if (!match) continue;
        final at = DateTime.tryParse(
          msg['timestamp'] ?? '',
        )?.millisecondsSinceEpoch;
        if (!submitted &&
            v['type'] == 'user_message' &&
            v['message'] is String) {
          prompt = v['message'];
          packet['_userAt'] = at;
        }
        if (v['type'] == 'item_completed' &&
            v['item']?['type'] == 'UserMessage') {
          final blocks = v['item']['content'];
          if (blocks is List) {
            final text = blocks
                .where((b) => b['type'] == 'text')
                .map((b) => b['text'])
                .join('\n');
            if (!submitted) {
              prompt = text;
              packet['_userAt'] = at;
            } else {
              prompt = '$prompt\n$text';
            }
            submitted = true;
          }
        }
      } else if (msg['type'] == 'user' &&
          msg['isMeta'] != true &&
          msg['sessionId'] == sid) {
        final c = msg['message']?['content'];
        if (c is String) prompt = c;
        if (c is List && c.isNotEmpty && c.every((b) => b['type'] == 'text')) {
          prompt = c.map((b) => b['text']).join('\n');
        }
      }
    }
    return prompt.startsWith('<') ? '' : prompt;
  } catch (_) {
    return '';
  }
}
