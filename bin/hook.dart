import 'dart:io';
import 'dart:convert';
import 'dart:async';
import 'package:turncast/core/registry.dart';
import 'package:turncast/core/history.dart';
import 'package:turncast/core/mode.dart';
import 'package:turncast/core/automatic.dart';

Future<void> main(List<String> args) async {
  final home = Platform.environment['HOME']!;
  final store = History(libraryPath(home));
  if (args.length == 2 &&
      args.first == 'forecast' &&
      RegExp(r'^[a-f0-9]{64}$').hasMatch(args.last)) {
    await automaticForecast((home: home, id: args.last, key: automaticKey()));
    return;
  }
  if (args.length != 2 || !Agent.values.any((a) => a.name == args[1])) {
    stderr.writeln(
      'turncast-hook [install|uninstall|status|stop|enable-deepseek|disable-deepseek] [codex|claude]',
    );
    exitCode = 64;
    return;
  }
  final agent = Agent.values.byName(args[1]);
  final reg = Registry(home, agent);
  if (args.first == 'stop') {
    try {
      final bytes = <int>[];
      await for (final chunk in stdin.timeout(const Duration(seconds: 2))) {
        if (bytes.length + chunk.length > 1024 * 1024) {
          throw const FormatException('overflow');
        }
        bytes.addAll(chunk);
      }
      final doc = store.read();
      final flags = History.state(doc, agent);
      if (flags['installed'] == true && flags['paused'] != true) {
        final packet = jsonDecode(utf8.decode(bytes));
        if (packet is Json && packet['hook_event_name'] == 'Stop') {
          final pending = store.record(
            agent,
            packet,
            currentPrompt(home, agent, packet),
            queue: true,
          );
          final runner = File(Platform.resolvedExecutable);
          final launcher = runner.uri.pathSegments.last == 'turncast-runtime'
              ? '${runner.parent.path}/turncast-hook'
              : runner.path;
          if (pending != null &&
              File(launcher).uri.pathSegments.last == 'turncast-hook') {
            await Process.start(
              launcher,
              ['forecast', pending],
              workingDirectory: home,
              mode: ProcessStartMode.detached,
            );
          }
        }
      }
    } catch (_) {
      // A prediction failure can never request another turn or block the agent.
    }
    stdout.writeln('{}');
    return;
  }
  if (agent == Agent.codex &&
      const ['enable-deepseek', 'disable-deepseek'].contains(args.first)) {
    store.setAutomatic(args.first == 'enable-deepseek');
    return;
  }
  if (!['install', 'uninstall', 'status'].contains(args.first)) {
    exitCode = 64;
    return;
  }
  if (args.first != 'status') {
    if (args.first == 'install' && !File(executable(home)).existsSync()) {
      stderr.writeln('请先将 turncast-hook 安装到 Turncast 数据目录');
      exitCode = 1;
      return;
    }
    final enabled = args.first == 'install';
    final changed = reg.setInstalled(enabled);
    store.mark(agent, enabled);
    stdout.writeln(
      changed ? 'Configuration updated' : 'No configuration changes',
    );
  }
  final status = History.state(store.read(), agent);
  stdout.writeln(
    jsonEncode({
      'agent': agent.name,
      'config': reg.config.path,
      'command': reg.registeredCommand,
      'registered': reg.installed(),
      'paused': status['paused'] == true,
      'last': status['last'],
      if (agent == Agent.codex) 'mode': PredictionMode.of(status).name,
      'automaticDeepSeek': status['deepSeekSince'] != null,
    }),
  );
}
