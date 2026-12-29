import 'dart:convert';
import 'core/registry.dart';

enum Wire {
  responses('OpenAI Responses', 'responses'),
  chat('OpenAI Chat Completions', 'chat/completions'),
  messages('Anthropic Messages', 'messages'),
  gemini('Gemini generateContent', 'generateContent'),
  ollama('Ollama Chat', 'chat');

  const Wire(this.label, this.suffix);
  final String label, suffix;
}

enum Provider {
  deepseek(
    'DeepSeek',
    'https://api.deepseek.com',
    'deepseek-flash',
    'DEEPSEEK_API_KEY',
    [Wire.responses, Wire.chat, Wire.messages],
  ),
  openai(
    'OpenAI',
    'https://api.openai.com/v1',
    'gpt-4.1-mini',
    'OPENAI_API_KEY',
    [Wire.responses, Wire.chat],
  ),
  anthropic(
    'Anthropic',
    'https://api.anthropic.com/v1',
    'claude-sonnet-4-6',
    'ANTHROPIC_API_KEY',
    [Wire.messages],
  ),
  google(
    'Google Gemini',
    'https://generativelanguage.googleapis.com/v1beta',
    'gemini-2.5-flash',
    'GEMINI_API_KEY',
    [Wire.gemini],
  ),
  qwen(
    '阿里云百炼',
    'https://dashscope.aliyuncs.com/compatible-mode/v1',
    'qwen-plus',
    'DASHSCOPE_API_KEY',
  ),
  kimi('Kimi', 'https://api.moonshot.cn/v1', 'kimi-k2.5', 'MOONSHOT_API_KEY'),
  glm(
    '智谱 GLM',
    'https://open.bigmodel.cn/api/paas/v4',
    'glm-4.7',
    'ZHIPUAI_API_KEY',
  ),
  openRouter(
    'OpenRouter',
    'https://openrouter.ai/api/v1',
    'openai/gpt-4.1-mini',
    'OPENROUTER_API_KEY',
    [Wire.chat, Wire.responses],
  ),
  siliconFlow(
    '硅基流动',
    'https://api.siliconflow.cn/v1',
    'Qwen/Qwen3-8B',
    'SILICONFLOW_API_KEY',
  ),
  ollama('Ollama', 'http://127.0.0.1:11434/api', 'qwen3:8b', '', [
    Wire.ollama,
    Wire.chat,
  ]),
  custom('自定义网关', '', '', '', [
    Wire.chat,
    Wire.responses,
    Wire.messages,
    Wire.gemini,
    Wire.ollama,
  ]);

  const Provider(
    this.label,
    this.base,
    this.model,
    this.env, [
    this.protocols = const [Wire.chat],
  ]);
  final String label, base, model, env;
  final List<Wire> protocols;
  String address(Wire wire) {
    if (this == deepseek && wire == Wire.messages) return '$base/anthropic/v1';
    if (this == ollama && wire == Wire.chat) return 'http://127.0.0.1:11434/v1';
    return base;
  }

  ModelConfig preset([Wire? protocol]) {
    final wire = protocol ?? protocols.first;
    return ModelConfig(this, wire, address(wire), model);
  }
}

bool _loopback(String host) =>
    const {'localhost', '127.0.0.1', '::1'}.contains(host);

/// Configuration contains no API secrets. A complete endpoint or an API base
/// including its provider-specific version prefix can be used.
class ModelConfig {
  const ModelConfig(this.provider, this.wire, this.base, this.model);
  final Provider provider;
  final Wire wire;
  final String base, model;
  String get title => '${provider.label} · $model';

  Uri get endpoint {
    if (!provider.protocols.contains(wire)) {
      throw const FormatException('该服务商不支持所选协议');
    }
    if (model.isEmpty ||
        model.length > 192 ||
        !RegExp(r'^[A-Za-z0-9_][A-Za-z0-9._:+/@-]*$').hasMatch(model) ||
        model.contains('..') ||
        model.startsWith('sk-') ||
        model.startsWith('AIza') ||
        model.startsWith('Bearer')) {
      throw const FormatException('请填写模型 ID，密钥应填入 API Key 栏');
    }
    if (wire == Wire.gemini && model.contains('/')) {
      throw const FormatException('Gemini 模型只填 ID，无需 models/ 前缀');
    }
    final uri = Uri.tryParse(base);
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        base.contains(RegExp(r'[@\s\\%]')) ||
        base.length > 1024 ||
        RegExp(r'/(?:sk-|AIza|Bearer)', caseSensitive: false).hasMatch(base)) {
      throw const FormatException('服务地址应为不含密钥、账号、查询参数或片段的 API 地址');
    }
    if (uri.scheme != 'https' &&
        !(uri.scheme == 'http' && _loopback(uri.host))) {
      throw const FormatException('远程接口必须使用 HTTPS，HTTP 仅限本机回环地址');
    }
    if (uri.port <= 0 || uri.port > 65535) {
      throw const FormatException('地址端口无效');
    }
    var path = uri.path.replaceFirst(RegExp(r'/+$'), '');
    if (path.isEmpty) {
      path = switch (wire) {
        Wire.ollama => '/api',
        Wire.gemini => '/v1beta',
        Wire.chat || Wire.responses when uri.host == 'api.deepseek.com' => '',
        _ => '/v1',
      };
    }
    if (wire == Wire.gemini) {
      path = path.replaceFirst(
        RegExp(r'/models(?:/[^/]+:generateContent)?$'),
        '',
      );
      path += '/models/$model:generateContent';
    } else if (!path.endsWith('/${wire.suffix}')) {
      if (wire == Wire.messages && !path.endsWith('/v1')) path += '/v1';
      path += '/${wire.suffix}';
    }
    return uri.replace(path: path);
  }

  bool get local => _loopback(endpoint.host);
  // Bind keys to a specific provider and destination, including the port.
  String get credentialId =>
      '${provider.name}|${wire.name}|${endpoint.toString()}';
  String? get environmentName {
    if (provider.env.isEmpty ||
        base.replaceFirst(RegExp(r'/+$'), '') != provider.address(wire)) {
      return null;
    }
    final canonical = provider.preset(wire).endpoint;
    if (endpoint.origin != canonical.origin) return null;
    return provider.env;
  }

  String environmentKey(Map<String, String> env) {
    final name = environmentName;
    if (name == null) return '';
    return (env[name] ??
            (provider == Provider.google ? env['GOOGLE_API_KEY'] : null) ??
            '')
        .trim();
  }

  Json toJson() => {
    'provider': provider.name,
    'protocol': wire.name,
    'base': base,
    'model': model,
  };
  factory ModelConfig.fromJson(Json map) {
    final c = ModelConfig(
      Provider.values.byName(map['provider']),
      Wire.values.byName(map['protocol']),
      map['base'],
      map['model'],
    );
    c.endpoint;
    return c;
  }
}

class ModelSettings {
  final Map<Provider, ModelConfig> profiles = {};
  Provider selected = Provider.deepseek;
  ModelConfig get current => forProvider(selected);
  ModelConfig forProvider(Provider provider) =>
      profiles[provider] ?? provider.preset();
  void choose(ModelConfig config) {
    config.endpoint;
    profiles[config.provider] = config;
    selected = config.provider;
  }

  String encode() => jsonEncode({
    'selected': selected.name,
    'profiles': profiles.values.map((c) => c.toJson()).toList(),
  });
  static ModelSettings load(String? raw) {
    final result = ModelSettings();
    if (raw == null) return result;
    final data = jsonDecode(raw) as Json;
    for (final value in data['profiles']) {
      result.choose(ModelConfig.fromJson(value));
    }
    result.selected = Provider.values.byName(data['selected']);
    result.current.endpoint;
    return result;
  }
}
