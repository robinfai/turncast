import 'dart:convert';
import 'dart:io';
import 'package:turncast/core/history.dart';
import 'package:turncast/core/forecast.dart';
import 'package:turncast/core/mode.dart';
import 'package:turncast/core/automatic.dart';
import 'package:turncast/remote.dart';
import 'package:turncast/core/registry.dart';
import 'package:turncast/core/thread.dart';

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln(
      'analyze_link codex://threads/… [--round=1] [--save] [--deepseek] [--native]',
    );
    exitCode = 64;
    return;
  }
  final home = Platform.environment['HOME']!;
  final rows = await readThread(home, args.first);
  final n = int.parse(
    args.where((s) => s.startsWith('--round=')).firstOrNull?.split('=').last ??
        rows.length.toString(),
  );
  if (n < 1 || n > rows.length) throw const FormatException('回合编号超出范围');
  final store = History(libraryPath(home));
  final result = predictAt(
    rows.take(n).toList(),
    (store.read()['rows'] as List).cast<Json>(),
    mode: args.contains('--native')
        ? PredictionMode.native
        : PredictionMode.enhanced,
  );
  final fields = await prepareForecast((
    home: home,
    row: result,
    events: <Json>[],
  ));
  result.addAll(fields);
  if (args.contains('--deepseek')) {
    final watch = Stopwatch()..start();
    final reply = await requestPrediction(
      automaticApi,
      automaticKey(),
      predictionPrompt(result),
      nativeMode: isNative(result),
      timeout: const Duration(seconds: 100),
    );
    adoptForecast(
      result,
      automaticApi,
      reply,
      watch.elapsedMilliseconds,
      automatic: false,
    );
  }
  if (args.contains('--save')) store.change((doc) => saveAnalysis(doc, result));
  stdout.writeln(
    jsonEncode({
      'session': result['session'],
      'count': rows.length,
      'selected': n,
      'examples': result['examples'].length,
      'inputHash': result['inputHash'],
      'mode': result['mode'],
      'messages': result['conversation'].length,
      if (!isNative(result)) 'window': result['prior'].length + 1,
      'suggestion': result['suggestion'],
      'engine': result['engine'],
      'reason': result['reason'],
    }),
  );
}
