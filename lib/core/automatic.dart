import 'dart:io';
import 'registry.dart';
import 'forecast.dart';
import 'history.dart';
import 'mode.dart';
import 'dynamic.dart';
import '../remote.dart'
    show ModelFailure, ModelRequester, requestPrediction, requestMetadata;
import 'snapshot.dart';
import '../model_config.dart';

// This subscription deliberately ignores the currently selected comparison
// provider, any gateway URL, and its credentials.
final automaticApi = Provider.deepseek.preset(Wire.responses);
String automaticKey() => automaticApi.environmentKey(Platform.environment);
int _now() => DateTime.now().millisecondsSinceEpoch;
Json? _find(Json doc, String id) =>
    (doc['rows'] as List).cast<Json>().where((r) => r['id'] == id).firstOrNull;
bool _permitted(Json doc, Json row) {
  final s = History.state(doc, Agent.codex);
  final since = s['deepSeekSince'];
  return since is int &&
      since == row['consent'] &&
      PredictionMode.of(s) == PredictionMode.of(row) &&
      row['time'] > since &&
      s['installed'] == true &&
      s['paused'] != true &&
      row['agent'] == 'codex' &&
      row['source'] != 'link' &&
      row['actual'] == null &&
      row['unverifiedNext'] != true &&
      row['primaryModel'] == null;
}

void adoptForecast(
  Json row,
  ModelConfig model,
  String suggestion,
  int elapsed, {
  required bool automatic,
}) {
  row['localSuggestion'] ??= row['suggestion'];
  row['localEngine'] ??= row['engine'];
  row['suggestion'] = suggestion;
  row['engine'] = isNative(row)
      ? 'Native · ${model.provider.label}'
      : '动态记忆 · ${model.provider.label}';
  row['primaryModel'] = {
    ...requestMetadata(model, row['inputHash']),
    'model': model.model,
    'provider': model.provider.label,
    'protocol': model.wire.label,
    'host': model.endpoint.authority,
    'time': _now(),
    'elapsedMs': elapsed,
    'automatic': automatic,
  };
  row['reason'] = isNative(row)
      ? '${model.model} · ${row["conversation"].length} 条有序消息 · $elapsed ms'
      : '${model.model} · ${row["examples"].length} 个历史场景 · $elapsed ms${automatic ? " · 自动预测" : ""}';
  row.remove('review');
  row.remove('preference');
  row.remove('jobError');
  row['job'] = 'done';
}

bool mayResume(Json doc, Json row, {required bool hasKey}) {
  if (!_permitted(doc, row)) return false;
  final age = _now() - (row['jobTime'] ?? row['time'] as int);
  return switch (row['job']) {
    'queued' => age > 4000,
    'needsKey' => hasKey,
    'preparing' => age > 300000,
    _ => false,
  };
}

typedef AutoJob = ({String home, String id, String key});
Future<void> automaticForecast(AutoJob job) =>
    processStop(job, requestPrediction);

/// A claim is made before reading any history. A second atomic check happens
/// immediately before sending. Never resend an uncertain network request.
Future<void> processStop(AutoJob job, ModelRequester requester) async {
  final store = History(libraryPath(job.home));
  final claim = '$pid-${DateTime.now().microsecondsSinceEpoch}';
  Json? snapshot;
  void mutate(void Function(Json, Json) edit) => store.change((doc) {
    final row = _find(doc, job.id);
    if (row != null && row['claim'] == claim) edit(row, doc);
  });
  try {
    store.change((doc) {
      final r = _find(doc, job.id);
      if (r == null || !_permitted(doc, r)) return;
      if (r['job'] != 'queued' &&
          !mayResume(doc, r, hasKey: job.key.isNotEmpty)) {
        return;
      }
      r['job'] = 'preparing';
      r['claim'] = claim;
      r['jobTime'] = _now();
      snapshot = {...r};
    });
    final row = snapshot;
    if (row == null) return;
    Json? input;
    if (row['inputHash'] != null) {
      savedPrompt(row);
      input = row;
    } else {
      // Stop can fire shortly before the terminal task_complete event is flushed.
      for (int i = 0; i < 5; i++) {
        try {
          input = await prepareForecast((
            home: job.home,
            row: row,
            events: <Json>[],
          ));
          break;
        } on FormatException {
          if (i == 4) rethrow;
          await Future<void>.delayed(Duration(milliseconds: 450 * (1 << i)));
        }
      }
    }
    final context = input!;
    if (DateTime.parse(context['cutoff']).millisecondsSinceEpoch <
        row['consent']) {
      throw const FormatException('所选回合早于授权时间');
    }
    final prompt = predictionPrompt(context);
    bool allowed = false;
    mutate((r, doc) {
      if (!_permitted(doc, r)) {
        r['job'] = 'cancelled';
        return;
      }
      if (context != row) r.addAll(context);
      if (r['inputHash'] != fingerprint(prompt) ||
          fingerprint(predictionPrompt(r)) != r['inputHash']) {
        r['job'] = 'cancelled';
        return;
      }
      if (job.key.isEmpty) {
        r['job'] = 'needsKey';
        return;
      }
      r['job'] = 'sending';
      r['jobTime'] = _now();
      allowed = true;
    });
    if (!allowed) return;
    final watch = Stopwatch()..start();
    final prediction = await requester(
      automaticApi,
      job.key,
      prompt,
      nativeMode: isNative(context),
      timeout: const Duration(seconds: 100),
    );
    mutate((r, doc) {
      if (r['inputHash'] != context['inputHash'] || r['job'] != 'sending') {
        return;
      }
      if (!_permitted(doc, r)) {
        r['job'] = 'cancelled';
        return;
      }
      adoptForecast(
        r,
        automaticApi,
        prediction,
        watch.elapsedMilliseconds,
        automatic: true,
      );
    });
  } catch (e) {
    mutate((r, doc) {
      r['job'] = 'failed';
      r['jobError'] = e is ModelFailure ? e.message : '未能读取完整会话，保留本地建议。';
    });
  }
}
