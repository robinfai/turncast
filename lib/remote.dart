import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'core/registry.dart';
import 'model_config.dart';
import 'core/dynamic.dart' show fingerprint, taskInstruction;

export 'core/dynamic.dart' show taskInstruction, remoteData, predictionPrompt;

const probePrompt = '这是一条连通性测试。请只回复 OK。';

class ModelFailure implements Exception {
  const ModelFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

List<Json> nativeMessages(String prompt) {
  final items = (jsonDecode(prompt) as List).cast<Json>();
  if (items.length < 3 ||
      items.last['role'] != 'user' ||
      items.last['content'] != taskInstruction ||
      items[items.length - 2]['role'] != 'assistant' ||
      items.any(
        (m) =>
            m.length != 2 ||
            !const {'user', 'assistant'}.contains(m['role']) ||
            m['content'] is! String ||
            (m['content'] as String).trim().isEmpty,
      )) {
    throw const FormatException('无效的 Native 角色或指令');
  }
  return items;
}

Json requestBody(ModelConfig c, String prompt, {bool nativeMode = false}) {
  final messages = nativeMode
      ? nativeMessages(prompt)
      : <Json>[
          {'role': 'user', 'content': prompt},
        ];
  return switch (c.wire) {
    Wire.responses => {
      'model': c.model,
      'stream': false,
      'max_output_tokens': 3000,
      if (c.provider == Provider.deepseek) 'reasoning': {'effort': 'high'},
      if (c.provider == Provider.openai) 'store': false,
      'input': [
        for (final m in messages)
          {
            'role': m['role'],
            'type': 'message',
            'content': m['role'] == 'assistant'
                ? m['content']
                : [
                    {'type': 'input_text', 'text': m['content']},
                  ],
          },
      ],
    },
    Wire.chat => {'model': c.model, 'messages': messages, 'stream': false},
    Wire.messages => {
      'model': c.model,
      'messages': messages,
      'max_tokens': 3000,
      'stream': false,
    },
    Wire.gemini => {
      'contents': [
        for (final m in messages)
          {
            'role': m['role'] == 'assistant' ? 'model' : 'user',
            'parts': [
              {'text': m['content']},
            ],
          },
      ],
    },
    Wire.ollama => {'model': c.model, 'messages': messages, 'stream': false},
  };
}

/// Record the effective generation settings without headers or credentials.
Json requestMetadata(ModelConfig config, String? inputHash) {
  final body = requestBody(config, '')
    ..remove('input')
    ..remove('messages')
    ..remove('contents');
  return {
    'hash': ?inputHash,
    'settings': body,
    'endpointHash': fingerprint(config.endpoint.toString()),
  };
}

Iterable<Json> _items(dynamic items) =>
    items is List ? items.whereType<Json>() : const Iterable.empty();
String _text(dynamic value) => value is String ? value : '';
String _parts(dynamic value, {String? type}) {
  return _items(value)
      .where((p) => p['thought'] != true && (type == null || p['type'] == type))
      .map((p) => _text(p['text']))
      .join('');
}

/// Extract only the final answer, never hidden reasoning or tool payloads.
String parsePrediction(Wire wire, Json response) {
  String text = '';
  if (response['error'] != null) throw const ModelFailure('服务返回错误，请检查模型、权限与额度');
  switch (wire) {
    case Wire.responses:
      if (response['status'] != null && response['status'] != 'completed') {
        throw const ModelFailure('模型未完成生成，请检查模型或输出限制');
      }
      text = _items(response['output'])
          .where((m) => m['role'] == 'assistant' && m['type'] == 'message')
          .map((m) => _parts(m['content'], type: 'output_text'))
          .join('\n')
          .trim();
      if (text.isEmpty) text = _text(response['output_text']);
    case Wire.chat:
      final choice = _items(response['choices']).firstOrNull;
      if ([
        'length',
        'content_filter',
        'tool_calls',
        'function_call',
      ].contains(choice?['finish_reason'])) {
        throw const ModelFailure('模型未返回完整文本');
      }
      final message = choice?['message'];
      if (message is Json &&
          (message['role'] == null || message['role'] == 'assistant')) {
        final content = message['content'];
        text = content is String ? content : _parts(content, type: 'text');
      }
    case Wire.messages:
      if ([
        'max_tokens',
        'tool_use',
        'refusal',
      ].contains(response['stop_reason'])) {
        throw const ModelFailure('模型未返回完整文本');
      }
      text = _parts(response['content'], type: 'text');
    case Wire.gemini:
      final choice = _items(response['candidates']).firstOrNull;
      if (choice?['finishReason'] != null &&
          choice?['finishReason'] != 'STOP') {
        throw const ModelFailure('Gemini 未完成生成，请检查内容或输出限制');
      }
      final content = choice?['content'];
      if (content is Json) text = _parts(content['parts']);
    case Wire.ollama:
      final message = response['message'];
      if (response['done'] != false &&
          message is Json &&
          message['role'] == 'assistant') {
        text = _text(message['content']);
      }
  }
  // A few chat gateways put the thinking block in the visible string.
  text = text
      .trim()
      .replaceFirst(RegExp(r'^<think>[\s\S]*?</think>\s*'), '')
      .trim();
  if (text.isEmpty || text.contains('<think>') || text.length > 12000) {
    throw const ModelFailure('没有可用的预测正文，请检查模型 ID 与接口协议');
  }
  return text;
}

String _statusError(int code) => switch (code) {
  401 || 403 => '密钥无效或没有模型权限',
  404 => '请检查 API 地址和模型 ID',
  429 => '请求过于频繁或额度不足',
  402 => '服务余额不足',
  400 || 422 => '请检查协议、模型和参数',
  >= 300 && < 400 => '已阻止重定向，请直接填写最终地址',
  >= 500 => '模型服务暂时不可用',
  _ => '模型请求失败',
};

typedef ModelRequester =
    Future<String> Function(
      ModelConfig config,
      String key,
      String prompt, {
      Duration timeout,
      bool nativeMode,
    });

/// null means the model deliberately withheld a suggestion. Permit the
/// one-line plain-text fallback used in the historical scoring protocol.
String? decodeSuggestion(String raw) {
  final value = raw
      .trim()
      .replaceFirst(RegExp(r'^```(?:json)?\s*'), '')
      .replaceFirst(RegExp(r'\s*```$'), '')
      .trim();
  dynamic parsed;
  try {
    parsed = jsonDecode(value);
  } on FormatException {
    if (!value.startsWith('{') && !value.startsWith('[')) parsed = value;
  }
  if (parsed is Json && parsed.containsKey('suggestion')) {
    parsed = parsed['suggestion'];
    if (parsed == null) return null;
  } else if (value == 'null') {
    return null;
  }
  if (parsed is! String ||
      parsed.trim().isEmpty ||
      parsed.trim().runes.length > 240 ||
      parsed.trim().contains(RegExp(r'[\r\n]'))) {
    throw const ModelFailure('没有有效的单条预测，未采用该回答');
  }
  return parsed.trim();
}

Future<String> requestPrediction(
  ModelConfig config,
  String secret,
  String prompt, {
  Duration timeout = const Duration(seconds: 60),
  bool nativeMode = false,
  void Function(Json usage)? onUsage,
}) async {
  final target = config.endpoint;
  final key = secret.trim();
  if (key.isEmpty && !config.local) throw const ModelFailure('请提供此服务的 API Key');
  if (RegExp(r'[^\x21-\x7E]').hasMatch(key)) {
    throw const ModelFailure('密钥含空格或无效字符');
  }
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  Future<String> post() async {
    final req = await client.postUrl(target);
    req.followRedirects = false;
    req.headers.contentType = ContentType.json;
    if (config.wire == Wire.messages) {
      req.headers.set('anthropic-version', '2023-06-01');
    }
    if (key.isNotEmpty) {
      switch (config.wire) {
        case Wire.messages:
          req.headers.set('x-api-key', key);
        case Wire.gemini:
          req.headers.set('x-goog-api-key', key);
        default:
          req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $key');
      }
    }
    req.add(
      utf8.encode(
        jsonEncode(requestBody(config, prompt, nativeMode: nativeMode)),
      ),
    );
    final res = await req.close();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ModelFailure(
        'HTTP ${res.statusCode} · ${_statusError(res.statusCode)}',
      );
    }
    final bytes = <int>[];
    await for (final chunk in res) {
      if (bytes.length + chunk.length > 4 * 1024 * 1024) {
        throw const ModelFailure('响应过大，已停止读取');
      }
      bytes.addAll(chunk);
    }
    final body = jsonDecode(utf8.decode(bytes));
    if (body is! Json) throw const ModelFailure('响应格式不匹配，请检查 API 地址和协议');
    final reply = parsePrediction(config.wire, body);
    if (onUsage != null) {
      final usage = body['usage'];
      onUsage({
        'model': body['model'],
        if (usage is Json) ...{
          'inputTokens': usage['input_tokens'],
          'outputTokens': usage['output_tokens'],
          'cachedTokens': usage['input_tokens_details']?['cached_tokens'],
        },
      });
    }
    if (key.length >= 6 && reply.contains(key)) {
      throw const ModelFailure('返回内容异常，已丢弃');
    }
    if (prompt == probePrompt) return reply;
    return decodeSuggestion(reply) ?? '';
  }

  try {
    return await post().timeout(timeout);
  } on ModelFailure {
    rethrow;
  } on TimeoutException {
    throw const ModelFailure('模型请求超时');
  } on HandshakeException {
    throw const ModelFailure('TLS 证书或安全连接验证失败');
  } on FormatException {
    throw const ModelFailure('服务未返回有效 JSON，请检查 API 地址和协议');
  } catch (_) {
    throw const ModelFailure('无法连接模型服务，请检查网络、地址和本地服务状态');
  } finally {
    client.close(force: true);
  }
}
