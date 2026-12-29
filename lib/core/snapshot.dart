import 'dart:convert';
import 'dynamic.dart';
import 'registry.dart';
import 'mode.dart';

// Private local data. A snapshot contains only candidates which survived
// the time, exclusion and content filters, before IDF and ranking.
Json freezeInput(Json input, List<Json> eligible, String project) {
  final prompt = predictionPrompt(input);
  if (isNative(input)) {
    return {
      'inputHash': fingerprint(prompt),
      'snapshot': {
        'version': 1,
        'mode': 'native',
        'prompt': prompt,
        'dataHash': fingerprint(jsonEncode(conversationOf(input))),
      },
    };
  }
  final candidates = {
    for (final item in eligible) fingerprint(jsonEncode(item)): item,
  };
  final ids = candidates.keys.toList()..sort();
  return {
    'inputHash': fingerprint(prompt),
    'memoryVersion': 2,
    'snapshot': {
      'version': 1,
      'retriever': 2,
      'cleaner': 2,
      'project': project,
      'prompt': prompt,
      'dataHash': fingerprint(remoteData(input)),
      'templateHash': fingerprint(predictionPrompt({'conversation': []})),
      'pool': ids,
      'poolHash': fingerprint(jsonEncode(ids)),
    },
    '_candidates': candidates,
  };
}

// Move each candidate into a shared, content-addressed dictionary once.
// Called under the same lock and atomic write as the row change. Pruning a
// forecast (including clear) removes every now-unreferenced fragment.
void compactSnapshots(Json doc) {
  final catalog = (doc['catalog'] as Json?) ?? <String, dynamic>{};
  final keep = <String>{};
  for (final row in [...doc['rows'], ...?doc['links']]) {
    final fresh = row.remove('_candidates') as Json?;
    if (fresh != null) catalog.addAll(fresh);
    for (final item in [row, ...?row['previousForecasts']]) {
      final ids = item['snapshot']?['pool'] as List?;
      if (ids != null) keep.addAll(ids.cast<String>());
    }
  }
  if (keep.isEmpty) {
    doc.remove('catalog');
  } else {
    catalog.removeWhere((key, _) => !keep.contains(key));
    doc['catalog'] = catalog;
  }
}

String savedPrompt(Json row) {
  final snapshot = row['snapshot'] as Json?;
  final text = snapshot == null ? predictionPrompt(row) : snapshot['prompt'];
  if (isNative(row) || snapshot?['mode'] == 'native') {
    if (!isNative(row) ||
        snapshot?['mode'] != 'native' ||
        snapshot?['version'] != 1 ||
        text is! String ||
        fingerprint(text) != row['inputHash'] ||
        fingerprint(jsonEncode(conversationOf(row))) != snapshot?['dataHash'] ||
        predictionPrompt(row) != text ||
        (row['examples'] as List).isNotEmpty) {
      throw const FormatException('Native 消息快照校验失败，请重新生成。');
    }
    return text;
  }
  if (text is! String ||
      fingerprint(text) != row['inputHash'] ||
      (snapshot != null &&
          snapshot['dataHash'] != fingerprint(remoteData(row)))) {
    throw const FormatException('预测快照校验失败，请重新生成。');
  }
  return text;
}

// Do not compare a new context with a result produced from another one.
void archiveForecast(Json row) {
  if (row['primaryModel'] == null && row['cloud'] == null) return;
  final earlier = (row['previousForecasts'] as List?) ?? [];
  row['previousForecasts'] = [
    {
      for (final field in [
        'session',
        'turn',
        'cutoff',
        'mode',
        'trimmed',
        'conversation',
        'examples',
        'inputHash',
        'snapshot',
        'suggestion',
        'primaryModel',
        'review',
        'preference',
        'cloud',
        'cloudMeta',
        'previousModels',
        'echoesRemoved',
      ])
        if (row[field] != null) field: row[field],
    },
    ...earlier.take(2),
  ];
  for (final key in [
    'cloud',
    'cloudMeta',
    'previousModels',
    'preference',
    'review',
  ]) {
    row.remove(key);
  }
}

// Pure replay: no transcripts, network, current index or true next message.
String replaySnapshot(Json row, Json catalog) {
  final text = savedPrompt(row);
  if (isNative(row)) return text;
  final s = row['snapshot'] as Json?;
  if (s == null || s['version'] != 1 || s['retriever'] != 2) {
    throw const FormatException('缺少可回放的检索快照');
  }
  final ids = (s['pool'] as List).cast<String>();
  if (fingerprint(jsonEncode(ids)) != s['poolHash']) {
    throw const FormatException('候选清单已变化');
  }
  final pool = <Json>[];
  for (final id in ids) {
    final item = catalog[id];
    if (item is! Json || fingerprint(jsonEncode(item)) != id) {
      throw const FormatException('历史候选缺失或被修改');
    }
    pool.add(item);
  }
  final rebuilt = dynamicInput(
    (row['conversation'] as List).cast<Json>(),
    pool,
    session: row['session'],
    project: s['project'],
    cutoff: DateTime.parse(row['cutoff']),
  );
  if (predictionPrompt(rebuilt) != text ||
      jsonEncode(rebuilt['examples']) != jsonEncode(row['examples'])) {
    throw const FormatException('重算的来源、顺序或提示词与快照不同');
  }
  return text;
}
