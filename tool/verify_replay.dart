// Offline verification. No credentials, transcript reads or text output.
import 'dart:io';
import 'package:turncast/core/history.dart';
import 'package:turncast/core/registry.dart';
import 'package:turncast/core/snapshot.dart';

void main(List<String> args) {
  if (args.length > 1) {
    throw ArgumentError('verify_replay.dart [history directory]');
  }
  final history = History(
    args.firstOrNull ?? libraryPath(Platform.environment['HOME']!),
  );
  final doc = history.read();
  int passed = 0, failed = 0;
  for (final row in [...doc['rows'], ...?doc['links']]) {
    for (final entry in [row, ...?row['previousForecasts']]) {
      if (entry['snapshot'] == null) continue;
      try {
        replaySnapshot(entry, doc['catalog'] ?? <String, dynamic>{});
        passed++;
      } catch (_) {
        failed++;
      }
    }
  }
  stdout.writeln('Verified $passed snapshots. Failed $failed.');
  if (failed != 0 || passed == 0) exitCode = 1;
}
