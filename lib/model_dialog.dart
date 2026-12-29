import 'dart:io';
import 'package:flutter/material.dart';
import 'model_config.dart';
import 'remote.dart';
import 'ui.dart';

/// No credentials are part of ModelSettings, native preferences or history.
class ModelAccess {
  final Map<String, String> _keys = {};
  final Map<String, String> environment;
  ModelAccess({Map<String, String>? environment})
    : environment = environment ?? Platform.environment;
  String cached(ModelConfig config) => _keys[config.credentialId] ?? '';
  void remember(ModelConfig config, String key) {
    forget(config);
    if (key.isNotEmpty) _keys[config.credentialId] = key;
  }

  void forget(ModelConfig config) => _keys.remove(config.credentialId);
  String resolve(ModelConfig config, [String typed = '']) {
    if (typed.trim().isNotEmpty) return typed.trim();
    if (cached(config).isNotEmpty) return cached(config);
    return config.environmentKey(environment);
  }
}

typedef ModelChoice = ({ModelConfig config, String key});

class ModelDialog extends StatefulWidget {
  const ModelDialog({
    super.key,
    required this.settings,
    required this.access,
    this.prompt,
    this.primary = false,
    this.automatic = false,
    this.nativeMode = false,
    this.requester = requestPrediction,
  });
  final ModelSettings settings;
  final ModelAccess access;
  final String? prompt;
  final bool primary, automatic, nativeMode;
  final ModelRequester requester;
  @override
  State<ModelDialog> createState() => _ModelDialogState();
}

class _ModelDialogState extends State<ModelDialog> with Components {
  late Provider provider;
  late Wire protocol;
  final base = TextEditingController(),
      model = TextEditingController(),
      keyInput = TextEditingController();
  bool testing = false, success = false;
  String feedback = '';
  bool get sending => widget.prompt != null;
  @override
  void initState() {
    super.initState();
    load(widget.settings.current);
  }

  void load(ModelConfig c) {
    provider = c.provider;
    protocol = c.wire;
    base.text = c.base;
    model.text = c.model;
    keyInput.clear();
    feedback = '';
  }

  @override
  void dispose() {
    base.dispose();
    model.dispose();
    keyInput.dispose();
    super.dispose();
  }

  ModelConfig get config =>
      ModelConfig(provider, protocol, base.text.trim(), model.text.trim());
  void changed({bool resetKey = false}) => setState(() {
    feedback = '';
    if (resetKey) keyInput.clear();
  });
  void changeProtocol(Wire value) => setState(() {
    if (base.text.trim() == provider.address(protocol)) {
      base.text = provider.address(value);
    }
    protocol = value;
    keyInput.clear();
    feedback = '';
  });

  Future<void> apply({bool probe = false}) async {
    if (testing) return;
    final settings = config;
    try {
      final destination = settings.endpoint;
      final secret = widget.access.resolve(settings, keyInput.text);
      if ((sending || probe) && secret.isEmpty && !settings.local) {
        throw const ModelFailure('请输入该地址的 API Key。');
      }
      if (!probe) {
        // Only a separately saved key may survive this dialog in process memory.
        Navigator.of(
          context,
        ).pop((config: settings, key: sending ? secret : keyInput.text.trim()));
        return;
      }
      setState(() {
        testing = true;
        feedback = '';
      });
      final timer = Stopwatch()..start();
      await widget.requester(
        settings,
        secret,
        probePrompt,
        timeout: const Duration(seconds: 30),
      );
      if (mounted) {
        setState(() {
          success = true;
          feedback =
              '连接成功 · ${destination.host} · ${timer.elapsedMilliseconds} ms';
        });
      }
    } on FormatException catch (e) {
      fail(e.message);
    } on ModelFailure catch (e) {
      fail(e.message);
    } finally {
      if (mounted && testing) setState(() => testing = false);
    }
  }

  void fail(String reason) {
    if (mounted) {
      setState(() {
        success = false;
        feedback = reason;
      });
    }
  }

  Widget picker<T>(
    String caption,
    List<T> options,
    T current,
    String Function(T) name,
    ValueChanged<T> onChange,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tx(caption, size: 12, color: muted, weight: 6),
        v6,
        Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 11),
          decoration: box(border: edge, radius: 8),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              key: ValueKey(caption),
              isDense: true,
              isExpanded: true,
              value: current,
              style: style(13, weight: 5),
              dropdownColor: paper,
              borderRadius: BorderRadius.circular(10),
              menuMaxHeight: 338,
              items: [
                for (final option in options)
                  DropdownMenuItem(
                    value: option,
                    child: tx(name(option), size: 13, lines: 1),
                  ),
              ],
              onChanged: testing || options.length < 2
                  ? null
                  : (v) {
                      if (v != null) onChange(v);
                    },
            ),
          ),
        ),
      ],
    );
  }

  Widget field(
    String name,
    TextEditingController controller,
    String placeholder, {
    bool secret = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tx(name, color: muted, size: 12, weight: 6),
        v6,
        TextField(
          key: ValueKey(name),
          controller: controller,
          enabled: !testing,
          obscureText: secret,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: !secret,
          style: style(12.5, mono: true),
          onChanged: (_) => changed(
            resetKey:
                controller == base ||
                controller == model && protocol == Wire.gemini,
          ),
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 11,
            ),
            hintText: placeholder,
            hintStyle: style(12, color: faint),
            enabledBorder: OutlineInputBorder(
              borderSide: BorderSide(color: edge),
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = config;
    String? issue;
    Uri? destination;
    try {
      destination = current.endpoint;
    } on FormatException catch (e) {
      issue = e.message;
    }
    final hasSaved =
        destination != null && widget.access.cached(current).isNotEmpty;
    final env = destination != null ? current.environmentName : null;
    final fromEnv =
        env != null &&
        current.environmentKey(widget.access.environment).isNotEmpty;
    final keyHint = hasSaved
        ? '已保留本次运行的密钥，输入可覆盖'
        : fromEnv
        ? '已检测到当前应用进程的环境变量'
        : destination != null && current.local
        ? '本机服务可留空'
        : env == null
        ? '输入该服务的密钥'
        : '请输入密钥，或为应用设置 $env';
    return Dialog(
      insetPadding: const EdgeInsets.all(22),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: 680,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 14, 13),
              child: Row(
                children: [
                  Icon(LucideIcons.slidersHorizontal, size: 17, color: accent),
                  h10,
                  tx(
                    sending
                        ? (widget.primary
                              ? (widget.nativeMode ? '确认 Native 预测' : '确认动态预测')
                              : '确认模型对比')
                        : '模型设置',
                    size: 16,
                    weight: 7,
                  ),
                  h10,
                  badge(
                    sending
                        ? '仅这一次'
                        : (widget.automatic ? 'Codex 自动预测已开' : '手动预测'),
                    color: green,
                  ),
                  const Spacer(),
                  iconBtn('关闭', LucideIcons.x, () => Navigator.pop(context)),
                ],
              ),
            ),
            rule(),
            Flexible(
              child: SingleChildScrollView(
                primary: false,
                padding: const EdgeInsets.fromLTRB(21, 16, 21, 17),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          flex: 4,
                          child: picker(
                            '服务商',
                            Provider.values,
                            provider,
                            (p) => p.label,
                            (p) => setState(
                              () => load(widget.settings.forProvider(p)),
                            ),
                          ),
                        ),
                        h14,
                        Expanded(
                          flex: 5,
                          child: picker(
                            '接口协议',
                            provider.protocols,
                            protocol,
                            (p) => p.label,
                            changeProtocol,
                          ),
                        ),
                      ],
                    ),
                    v12,
                    field('模型 ID', model, '填写服务商提供的模型 ID'),
                    v12,
                    field(
                      'API 基础地址',
                      base,
                      '例如 https://gateway.example.com/v1',
                    ),
                    v6,
                    if (issue != null)
                      tx(issue, size: 11.5, color: danger)
                    else
                      SelectableText(
                        'POST  $destination',
                        style: style(11.5, color: muted, mono: true),
                      ),
                    v12,
                    field('API Key', keyInput, keyHint, secret: true),
                    v6,
                    Row(
                      children: [
                        Expanded(
                          child: tx(
                            sending
                                ? '此处输入的密钥只用于本次请求，不更改默认配置。'
                                : '保存后仅在本次运行中记住密钥。修改地址不会沿用原地址的密钥。',
                            size: 11.5,
                            color: muted,
                          ),
                        ),
                        if (hasSaved && !sending && !testing)
                          link('忘记密钥', () {
                            widget.access.forget(current);
                            keyInput.clear();
                            changed();
                          }, color: danger),
                      ],
                    ),
                    v12,
                    if (sending) ...[
                      tx(
                        widget.nativeMode
                            ? 'Native · 按顺序逐条发送以下角色与正文'
                            : '将发送的完整提示词',
                        size: 12,
                        weight: 6,
                      ),
                      v6,
                      Container(
                        height: MediaQuery.sizeOf(context).height < 680
                            ? 110
                            : 166,
                        decoration: box(bg: plain, border: edge, radius: 8),
                        padding: const EdgeInsets.all(12),
                        child: SingleChildScrollView(
                          primary: false,
                          child: SelectableText(
                            widget.prompt!,
                            style: style(12, mono: true),
                          ),
                        ),
                      ),
                    ] else
                      Container(
                        decoration: box(bg: plain, border: edge, radius: 9),
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            tx('连接测试仅发送以下文字，可能产生少量费用。', weight: 6, size: 12),
                            v6,
                            tx(probePrompt, color: muted, size: 12),
                          ],
                        ),
                      ),
                    if (!sending) ...[
                      v12,
                      tx(
                        widget.automatic
                            ? 'Codex 新回合自动使用 DeepSeek Flash 官方接口。此处修改默认模型仅影响手动预测与对比。可在 Hook 管理中关闭自动预测。'
                            : '默认模型用于链接预测和手动对比。可在 Hook 管理中单独授权 Codex 自动预测。',
                        size: 12,
                        color: muted,
                      ),
                    ],
                    if (feedback.isNotEmpty) ...[
                      v12,
                      tx(
                        feedback,
                        size: 12,
                        color: success ? green : danger,
                        weight: 6,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            rule(),
            Container(
              color: plain,
              padding: const EdgeInsets.fromLTRB(17, 12, 18, 12),
              child: Row(
                children: [
                  if (!sending) ...[
                    btn(
                      testing ? '测试中…' : '测试连接',
                      LucideIcons.zap,
                      testing || issue != null
                          ? null
                          : () => apply(probe: true),
                    ),
                    h10,
                    link(
                      '重置预设',
                      testing
                          ? () {}
                          : () => setState(() => load(provider.preset())),
                    ),
                  ] else
                    Expanded(
                      child: tx('请核对目标地址和正文，再确认发送。', size: 12, color: muted),
                    ),
                  if (!sending) const Spacer(),
                  link('取消', () => Navigator.pop(context)),
                  h10,
                  btn(
                    sending ? '发送并预测' : '保存设置',
                    sending ? LucideIcons.arrowUpRight : LucideIcons.check,
                    testing || issue != null ? null : () => apply(),
                    filled: true,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
