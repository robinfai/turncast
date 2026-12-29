import 'dart:math';
import 'dynamic.dart';
import 'memory.dart';
import 'mode.dart';
import 'thread.dart';
import 'registry.dart';
import 'visible.dart';
import 'snapshot.dart';
import 'history.dart';

/// Preserve consecutive user messages. Fold assistant continuations into the
/// preceding turn, without crossing an interrupted or filtered turn.
List<Json> visibleWindow(List<Json> prefix) {
  final rounds = <Json>[];
  int? previous;
  for (final row in prefix) {
    final seq = row['sequence'] as int?;
    if (seq != null && previous != null && seq != previous + 1) rounds.clear();
    previous = seq;
    final users =
        (row['users'] as List?)?.cast<String>() ??
        [if (row['prompt'] != '') row['prompt'] as String];
    final answer = row['answer'] as String;
    if (answer.isEmpty) {
      rounds.clear();
      continue;
    }
    if (users.isEmpty) {
      if (row['noUser'] == true && rounds.isNotEmpty) {
        rounds.last['answer'] = '${rounds.last["answer"]}\n\n$answer';
      } else {
        rounds.clear();
      }
      continue;
    }
    rounds.add({'users': users, 'answer': answer});
  }
  final window = <Json>[];
  int chars = 0;
  for (final r in rounds.reversed.take(8)) {
    final messages = <Json>[
      for (final u in r['users']) {'role': 'user', 'content': u},
      {'role': 'assistant', 'content': r['answer']},
    ];
    final size = messages.fold<int>(
      0,
      (n, m) => n + (m['content'] as String).runes.length,
    );
    if (chars + size > 12000) {
      if (window.isEmpty) {
        final user = compactMemory(r['users'].last, 2997);
        window.addAll([
          {'role': 'user', 'content': user},
          {
            'role': 'assistant',
            'content': compactMemory(r['answer'], 11997 - user.runes.length),
          },
        ]);
      }
      break;
    }
    window.insertAll(0, messages);
    chars += size;
  }
  if (window.isEmpty) throw const FormatException('该回合缺少可用于预测的公开对话。');
  return window;
}

List<Json> _rounds(List<Json> messages) {
  final rounds = <Json>[];
  final users = <String>[];
  for (final message in messages) {
    if (message['role'] == 'user') {
      users.add(message['content']);
      continue;
    }
    rounds.add({'user': users.join('\n'), 'assistant': message['content']});
    users.clear();
  }
  return rounds;
}

/// Session metadata is used for ranking only. The text sent to any model is
/// always rendered by predictionPrompt from this immutable input.
Json buildForecast(
  Json row,
  List<Json> prefix,
  List<Json> history, {
  List<Json> previous = const [],
}) {
  final last = prefix.last;
  if (last['session'] != row['session'] || last['turn'] != row['turn']) {
    throw const FormatException('无法定位指定的预测回合');
  }
  final cutoff =
      DateTime.tryParse(last['finished'] ?? '') ??
      DateTime.fromMillisecondsSinceEpoch(last['time'], isUtc: true);
  if (isNative(row)) {
    if (row['agent'] != 'codex') {
      throw const FormatException('Native 仅支持 Codex');
    }
    // Only completed, public, same-thread text enters Native. Never query
    // the cross-session index or use the local fallback as an example.
    final messages = <Json>[];
    int chars = 0;
    bool trimmed = false;
    for (final t in prefix.reversed) {
      final timeline = t['timeline'];
      if (timeline is! List || timeline.isEmpty) {
        throw const FormatException('缺少原始消息顺序，请重新读取记录');
      }
      final turn = timeline.cast<Json>();
      final size = turn.fold<int>(
        0,
        (n, m) => n + (m['content'] as String).runes.length,
      );
      if (chars + size > 64000) {
        trimmed = true;
        if (messages.isEmpty) {
          // Keep the initiating message and most recent progress for a very long turn.
          final first = turn.firstWhere(
            (m) => m['role'] == 'user',
            orElse: () => turn.first,
          );
          chars = (first['content'] as String).runes.length;
          for (final m in turn.reversed) {
            if (identical(m, first)) break;
            chars += (m['content'] as String).runes.length;
            if (chars > 64000) break;
            messages.insert(0, m);
          }
          messages.insert(0, first);
        }
        break;
      }
      chars += size;
      messages.insertAll(0, turn);
    }
    if (!messages.any((m) => m['role'] == 'user') ||
        messages.last['role'] != 'assistant') {
      throw const FormatException('没有足够的可见对话用于 Native 预测');
    }
    final input = <String, dynamic>{
      'mode': 'native',
      'conversation': messages,
      'examples': <Json>[],
    };
    return {
      ...input,
      'cutoff': cutoff.toUtc().toIso8601String(),
      'prompt': last['prompt'],
      'answer': last['answer'],
      'prior': <Json>[],
      'trimmed': trimmed,
      ...freezeInput(input, [], ''),
    };
  }
  final messages = visibleWindow(prefix);
  // A user may ask the agent what the previous prediction was. Quoted
  // model output in the answer must not reinforce itself on the next turn.
  final quotes = <String>{};
  for (final old in previous) {
    if (old['session'] != row['session'] ||
        old['turn'] == row['turn'] ||
        old['agent'] != row['agent']) {
      continue;
    }
    for (final run in [old, ...?old['previousForecasts']]) {
      for (final result in [
        {'text': run['suggestion'], 'time': run['primaryModel']?['time']},
        {'text': run['cloud'], 'time': run['cloudMeta']?['time']},
        ...?run['previousModels'],
      ]) {
        final value = result['text'];
        final at = result['time'];
        if (value is String &&
            value.trim().runes.length >= 6 &&
            at is int &&
            at < cutoff.millisecondsSinceEpoch) {
          final text = visibleText(value);
          if (text.runes.length >= 6) quotes.add(text);
        }
      }
    }
  }
  var removed = 0;
  final ordered = quotes.toList()..sort((a, b) => b.length.compareTo(a.length));
  for (final m in messages.where((m) => m['role'] == 'assistant')) {
    for (final quote in ordered) {
      if ((m['content'] as String).contains(quote)) {
        m['content'] = m['content'].replaceAll(quote, '[已省略前次预测]');
        removed++;
      }
    }
  }
  final eligible = <Json>[];
  final project = projectTag(last['cwd'] ?? '');
  final input = dynamicInput(
    messages,
    history,
    session: row['session'],
    project: project,
    cutoff: cutoff,
    eligible: eligible,
  );
  final turns = _rounds(messages);
  return {
    ...input,
    'mode': PredictionMode.enhanced.name,
    'prior': turns.take(turns.length - 1).toList(),
    'prompt': turns.last['user'],
    'answer': turns.last['assistant'],
    'cutoff': cutoff.toUtc().toIso8601String(),
    'echoesRemoved': removed,
    ...freezeInput(input, eligible, project),
  };
}

List<Json> _eventTurns(Json row, List<Json> events) {
  final same =
      events
          .where(
            (e) =>
                e['agent'] == row['agent'] &&
                e['session'] == row['session'] &&
                e['time'] < row['time'] &&
                e['source'] != 'link',
          )
          .toList()
        ..sort((a, b) => a['time'].compareTo(b['time']));
  return [
    for (final e in [...same.skip(max(0, same.length - 7)), row])
      {
        ...e,
        'prompt': visibleText(e['prompt']),
        'answer': visibleText(e['answer']),
      },
  ];
}

List<Json> _eventPool(List<Json> events, String agent) {
  final pool = <Json>[];
  for (final row in events) {
    if (row['agent'] != agent ||
        row['source'] == 'link' ||
        row['actualAt'] == null ||
        row['actual'] == null) {
      continue;
    }
    final u = visibleText(row['prompt'], memory: true),
        a = visibleText(row['answer'], memory: true),
        z = visibleText(row['actual'], memory: true);
    if (u.isEmpty ||
        a.isEmpty ||
        z.isEmpty ||
        z.runes.length > 300 ||
        row['actualAt'] - row['time'] > 43200000) {
      continue;
    }
    pool.add({
      'thread': row['session'],
      'source': row['turn'],
      'project': projectTag(row['cwd']),
      'finished': DateTime.fromMillisecondsSinceEpoch(
        row['time'],
        isUtc: true,
      ).toIso8601String(),
      'available': DateTime.fromMillisecondsSinceEpoch(
        row['recordedAt'] ?? row['actualAt'],
        isUtc: true,
      ).toIso8601String(),
      'seen': DateTime.fromMillisecondsSinceEpoch(
        row['actualAt'],
        isUtc: true,
      ).toIso8601String(),
      'user': compactMemory(u, 225),
      'assistant': compactMemory(a, 345),
      'actual_next_user': z,
    });
  }
  return pool;
}

typedef ForecastJob = ({String home, Json row, List<Json> events});

/// Both entry points resolve the exact completed turn again in the worker
/// isolate. Never substitute the latest turn when the selected one is missing.
Future<Json> prepareForecast(ForecastJob job) async {
  final row = job.row;
  if (row['agent'] != Agent.codex.name) {
    return buildForecast(
      row,
      _eventTurns(row, job.events),
      _eventPool(job.events, row['agent']),
    );
  }
  final id = threadId('codex://threads/${row["session"]}');
  final file = await resolveThread(job.home, id);
  final prefix = await readCodexFile(
    file,
    id,
    through: row['turn'],
    ordered: isNative(row),
  );
  if (prefix.isEmpty || prefix.last['turn'] != row['turn']) {
    throw const FormatException('会话还未写完，未找到所选的已完成回合。');
  }
  if (isNative(row)) return buildForecast(row, prefix, []);
  final index = await refreshIndex(job.home);
  final pool = indexedPool(index);
  return {
    ...buildForecast(row, prefix, pool, previous: _previousForecasts(job.home)),
    'indexed': pool.length,
    'indexErrors': index['errors'],
  };
}

List<Json> _previousForecasts(String home) {
  final doc = History(libraryPath(home)).read();
  return [
    ...(doc['rows'] as List).cast<Json>(),
    ...?(doc['links'] as List?)?.cast<Json>(),
  ];
}

Future<int> rebuildIndex(String home) async =>
    indexedPool(await refreshIndex(home)).length;
