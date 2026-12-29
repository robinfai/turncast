import 'dart:convert';
import 'dart:io';

typedef Json = Map<String, dynamic>;

enum Agent {
  codex('Codex', '.codex', 'hooks.json'),
  claude('Claude Code', '.claude', 'settings.json');

  const Agent(this.label, this.folder, this.file);
  final String label, folder, file;
  String config(String home) => '$home/$folder/$file';
}

String support(String home) => '$home/Library/Application Support/Turncast';
String libraryPath(String home) => '${support(home)}/History.turncast';
String legacyExecutable(String home) => '${support(home)}/turncast-hook';
String executable(String home) {
  final contents = File(Platform.resolvedExecutable).parent.parent;
  if (contents.path.endsWith('.app/Contents')) {
    final helper = File('${contents.path}/Helpers/turncast-hook');
    if (helper.existsSync()) return helper.path;
  }
  return legacyExecutable(home);
}

String quoteShell(String s) => "'${s.replaceAll("'", "'\\''")}'";
String command(String home, Agent agent) =>
    '${quoteShell(executable(home))} stop ${agent.name}';

void atomicWrite(
  File file,
  Object value, {
  String? expect,
  bool compare = false,
}) {
  final tmp = File(
    '${file.path}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
  );
  try {
    tmp.createSync(exclusive: true);
    tmp.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(value)}\n',
      flush: true,
    );
    if (compare &&
        (file.existsSync() ? file.readAsStringSync() : null) != expect) {
      throw const FormatException('配置已被其他程序修改，请刷新再试');
    }
    tmp.renameSync(file.path);
  } finally {
    if (tmp.existsSync()) tmp.deleteSync();
  }
}

void noLink(String path) {
  if (FileSystemEntity.typeSync(path, followLinks: false) ==
      FileSystemEntityType.link) {
    throw const FormatException('为保护原配置，不修改符号链接');
  }
}

class Registry {
  final String home;
  final Agent agent;
  Registry(this.home, this.agent);
  File get config => File(agent.config(home));
  String get _legacy =>
      '${quoteShell(legacyExecutable(home))} stop ${agent.name}';
  String get cmd => command(home, agent);
  List<dynamic> _groups(Json doc) {
    final hooks = doc.putIfAbsent('hooks', () => <String, dynamic>{});
    if (hooks is! Json) throw const FormatException('hooks 字段不是对象');
    final groups = hooks.putIfAbsent('Stop', () => <dynamic>[]);
    if (groups is! List ||
        groups.any((g) => g is! Json || g['hooks'] is! List)) {
      throw const FormatException('无法识别 Stop 配置，未修改');
    }
    return groups;
  }

  bool _mine(dynamic h) =>
      h is Json &&
      h['type'] == 'command' &&
      (h['command'] == cmd || h['command'] == _legacy);
  String get registeredCommand {
    try {
      if (config.existsSync()) {
        final groups = _groups(jsonDecode(config.readAsStringSync()) as Json);
        for (final g in groups) {
          for (final h in g['hooks'] as List) {
            if (_mine(h)) return h['command'];
          }
        }
      }
    } on Object {
      // The actual update rechecks the file and reports read/parse failures.
    }
    return cmd;
  }

  bool _has(dynamic group) => (group['hooks'] as List).any(_mine);
  bool installed() {
    if (!config.existsSync()) return false;
    return _groups(jsonDecode(config.readAsStringSync()) as Json).any(_has);
  }

  bool setInstalled(bool enable) {
    noLink(config.parent.path);
    noLink(config.path);
    if (!config.parent.existsSync()) {
      if (!enable) return false;
      config.parent.createSync(recursive: true);
    }
    final before = config.existsSync() ? config.readAsStringSync() : null;
    final doc = before == null ? <String, dynamic>{} : jsonDecode(before);
    if (doc is! Json) throw const FormatException('无效的配置文件');
    final groups = _groups(doc);
    if (groups.any(_has) == enable) return false;
    if (enable) {
      final target = executable(home);
      if (target.contains('/AppTranslocation/') ||
          target.startsWith('/Volumes/Turncast')) {
        throw const FormatException('请先将 Turncast 拖到应用程序文件夹，再从那里打开并注册。');
      }
      groups.add({
        'hooks': [
          {'type': 'command', 'command': cmd, 'timeout': 5},
        ],
      });
    } else {
      groups.removeWhere((g) {
        if (!_has(g)) return false;
        (g['hooks'] as List).removeWhere(_mine);
        return (g['hooks'] as List).isEmpty;
      });
      if (groups.isEmpty) doc['hooks'].remove('Stop');
    }
    if (before != null) {
      final backup = File(
        '${config.path}.turncast-${DateTime.now().microsecondsSinceEpoch}.bak',
      );
      backup.createSync(exclusive: true);
      backup.writeAsStringSync(before, flush: true);
    }
    atomicWrite(config, doc, expect: before, compare: true);
    return true;
  }
}
