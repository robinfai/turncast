import 'dart:io';
import 'predict.dart';

// Only public user text and final answers are eligible. Never traverse tool,
// reasoning, system or developer blocks. Do not include request wrappers.
final _wrapper = RegExp(
  r'^# (Response annotations|Files mentioned by the user|Context from my IDE):.*?#+ My request(?: for Codex)?:\s*',
  dotAll: true,
);
final _blocked = RegExp(
  r'BEGIN [A-Z ]*PRIVATE KEY|api[ _-]?key\s*[:=]|authorization\s*:|bearer\s+[\w.-]+|sk-[a-z0-9_-]{12}|gh[pousr]_|AKIA[A-Z0-9]{16}|AIza[A-Za-z0-9_-]{28}|(?:password|secret|token)\s*[:=]|凭据[:：]|密钥[:：]|密码[:：]|<environment_context>|<instructions>|<developer>|<subagent|# AGENTS\.md|<response-annotations|<send_user_message|<tool_call|<system>',
  caseSensitive: false,
);
final _account = Platform.environment['USER'] ?? '';
final _redactions = <RegExp, String>{
  RegExp(r'^\s*(?:[\ue000-\uf8ff]|::[a-z-]+\{).*', multiLine: true): '[界面内容]',
  RegExp(r'!\[[^\]]{0,128}\]\([^)]{1,1024}\)'): '[配图]',
  RegExp(
    r'(?:https?|file|codex|plugin|app|ssh)://[^\s\]\)<>，。；：、）\x60]+',
    caseSensitive: false,
  ): '[链接]',
  RegExp(
    r'/(?:Users|private|tmp|var|home|Volumes|opt|Applications|usr|mnt|root)/[^\s\]\)<>，。；：、）\x60]*',
  ): '[路径]',
  RegExp(r'\b[a-fA-F0-9]{8}-[a-fA-F0-9-]{27,}\b'): '[编号]',
  RegExp(r'(?<![a-zA-Z0-9])(?:[a-f0-9]{7,40})(?![a-zA-Z0-9])'): '[编号]',
  if (_account.length >= 4)
    RegExp(RegExp.escape(_account), caseSensitive: false): '[用户]',
  RegExp(
    r'[\w.-]+@[\w.-]+\.[a-z]{2,}|\b\d{1,3}(?:\.\d{1,3}){3}\b',
    caseSensitive: false,
  ): '[地址]',
  RegExp(r'(?:/[\w.+_-]+){3,}'): '[路径]',
  RegExp(r'~[/\\][\w./_-]+'): '[目录]',
  RegExp(
    r'\b(?:[a-z0-9_-]+\.)+(?:cc|cn|com|xyz|dev|org|biz|net|co|me|tech|ai|icu|top|io|app)\b',
    caseSensitive: false,
  ): '[站点]',
  RegExp(r'[a-zA-Z0-9_=-]{38,}'): '[标识]',
  RegExp(
    r'git@[\w.-]+[:/]\S+|\b[a-z0-9._-]+/[a-z0-9._-]+\.git\b',
    caseSensitive: false,
  ): '[仓库]',
  RegExp(
    r'\b[a-zA-Z][a-zA-Z0-9_]{2,}[-_]?[a-zA-Z]*[/\\](?:[A-Za-z0-9_.-]+/){1,}[a-zA-Z0-9_.-]+',
  ): '[位置]',
  RegExp(r'[\ue000-\uf8ff].*'): '[界面内容]',
};
final _markdownLink = RegExp(
  r'\[([^\]\n]{1,120})\]\((?:/|https?://|[a-z][\w.-]+://)[^)\n]+\)',
);
final _slug = RegExp(
  r'\b(?:[a-z0-9]+[-_]){2,}[a-z0-9]+\b',
  caseSensitive: false,
);
String visibleText(String raw, {bool memory = false}) {
  var s = raw.trim().replaceFirst(_wrapper, '').trim();
  if (s.startsWith('<') ||
      s.startsWith('# Files') ||
      s.startsWith('## Referenced') ||
      _blocked.hasMatch(s)) {
    return '';
  }
  s = s.replaceAllMapped(
    _markdownLink,
    (m) => m[0]!.startsWith('[') && m.start > 0 && s[m.start - 1] == '!'
        ? m[0]!
        : m[1]!,
  );
  for (final e in _redactions.entries) {
    s = s.replaceAll(e.key, e.value);
  }
  return clip(s.replaceAll(_slug, memory ? '[标识]' : '[项目标识]').trim(), 12000);
}
