import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'core/thread.dart';
import 'core/mode.dart';
import 'core/registry.dart';
import 'ui.dart';

Future<List<Json>> _load(List<String> pair) =>
    readThread(pair.first, pair.last);

class LinkDialog extends StatefulWidget {
  final String home, initial;
  final List<Json> records;
  final PredictionMode initialMode;
  final Future<bool> Function() grant;
  const LinkDialog({
    super.key,
    required this.home,
    required this.records,
    required this.grant,
    this.initial = '',
    this.initialMode = PredictionMode.enhanced,
  });
  @override
  State<LinkDialog> createState() => _LinkDialogState();
}

class _LinkDialogState extends State<LinkDialog> with Components {
  Json? preview;
  late PredictionMode mode = widget.initialMode;
  final scroll = ScrollController();
  late final controller = TextEditingController(text: widget.initial);
  List<Json> rows = [];
  int index = 0;
  String error = '';
  bool loading = false;
  @override
  void dispose() {
    scroll.dispose();
    controller.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final input = controller.text;
    setState(() {
      error = '';
      loading = true;
      rows = [];
    });
    try {
      threadId(input);
      if (!await widget.grant()) {
        throw const FormatException('需要选择本机 .codex 目录才能读取会话。');
      }
      final result = await compute(_load, [widget.home, input]);
      if (!mounted) return;
      setState(() {
        rows = result;
        select(rows.length - 1);
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException
              ? e.message
              : '无法读取会话，请检查目录权限或文件是否损坏。',
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void select(int n) {
    index = n;
    preview = predictAt(rows.take(n + 1).toList(), widget.records, mode: mode);
  }

  void reset() {
    setState(() {
      rows = [];
      preview = null;
      error = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final result = rows.isEmpty ? null : preview;
    final width = MediaQuery.sizeOf(context).width;
    final height = MediaQuery.sizeOf(context).height;
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: width.clamp(0, 725).toDouble(),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 13, 12, 13),
              child: Row(
                children: [
                  Icon(LucideIcons.link2, size: 18, color: accent),
                  h10,
                  tx('从会话链接选择轮次预测', size: 15, weight: 6),
                  h10,
                  badge('发送前确认', color: green),
                  const Spacer(),
                  iconBtn('关闭', LucideIcons.x, () => Navigator.pop(context)),
                ],
              ),
            ),
            rule(),
            Flexible(
              child: SingleChildScrollView(
                primary: false,
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    modePicker(
                      mode,
                      (m) => setState(() {
                        mode = m;
                        if (rows.isNotEmpty) select(index);
                      }),
                    ),
                    v12,
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            autofocus: true,
                            enabled: !loading,
                            controller: controller,
                            style: style(13),
                            onSubmitted: (_) => load(),
                            onChanged: (_) => reset(),
                            decoration: InputDecoration(
                              hintText: '粘贴 codex://threads/… 或 Markdown 链接',
                              hintStyle: style(12, color: faint),
                              isDense: true,
                              contentPadding: const EdgeInsets.all(12),
                              enabledBorder: OutlineInputBorder(
                                borderSide: BorderSide(color: edge),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              suffixIcon: iconBtn(
                                '从剪贴板粘贴',
                                LucideIcons.clipboard,
                                () async {
                                  final text = await Clipboard.getData(
                                    'text/plain',
                                  );
                                  if (mounted &&
                                      !loading &&
                                      text?.text != null) {
                                    controller.text = text!.text!;
                                    reset();
                                  }
                                },
                              ),
                            ),
                          ),
                        ),
                        h10,
                        btn(
                          '读取会话',
                          LucideIcons.arrowRight,
                          loading ? null : load,
                          filled: true,
                        ),
                      ],
                    ),
                    v12,
                    tx(
                      '仅分析本机已完成的回合。首次读取请选择 .codex 目录。仅使用截至所选时点的最近 8 轮可见对话。',
                      size: 12,
                      color: muted,
                    ),
                    if (error.isNotEmpty) ...[v12, tx(error, color: danger)],
                    if (loading) ...[v12, const LinearProgressIndicator()],
                    if (result != null) ...[
                      v12,
                      Row(
                        children: [
                          agentBadge(Agent.codex),
                          h10,
                          Expanded(
                            child: tx(
                              folder(result['cwd']),
                              lines: 1,
                              mono: true,
                              weight: 6,
                            ),
                          ),
                          tx('${rows.length} 个已完成回合', size: 12, color: muted),
                        ],
                      ),
                      v12,
                      SizedBox(
                        height: (height * .29).clamp(130.0, 253.0),
                        child: Scrollbar(
                          controller: scroll,
                          thumbVisibility: rows.length > 2,
                          child: ListView.separated(
                            controller: scroll,
                            padding: const EdgeInsets.only(right: 11),
                            itemCount: rows.length,
                            separatorBuilder: (_, _) => v6,
                            itemBuilder: (_, i) {
                              final n = rows.length - i - 1;
                              final row = rows[n];
                              final on = n == index;
                              return Container(
                                decoration: box(
                                  bg: on ? tint : paper,
                                  border: on ? accent : edge,
                                ),
                                child: Tap(
                                  key: ValueKey('turn-$n'),
                                  onTap: () => setState(() => select(n)),
                                  child: Padding(
                                    padding: const EdgeInsets.all(11),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Row(
                                          children: [
                                            tx(
                                              '第 ${row["index"]} 轮   ·   ${stamp(row["time"], full: true)}',
                                              weight: 6,
                                              size: 11,
                                              color: on ? accent : muted,
                                            ),
                                            const Spacer(),
                                            if (on)
                                              tx(
                                                '✓ 当前预测轮次',
                                                color: accent,
                                                weight: 6,
                                                size: 11,
                                              ),
                                          ],
                                        ),
                                        v6,
                                        if (row['prompt'] != '')
                                          tx(
                                            '你  ${row["prompt"]}',
                                            weight: 6,
                                            lines: 1,
                                            size: 12.5,
                                          ),
                                        tx(
                                          'Codex  ${row["answer"]}',
                                          size: 12,
                                          color: muted,
                                          lines: 1,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      v12,
                      Container(
                        decoration: box(border: accent.withValues(alpha: .3)),
                        padding: const EdgeInsets.all(13),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Mark(size: 16),
                                h6,
                                tx(
                                  '第 ${result["index"]} 轮后的预测',
                                  color: accent,
                                  weight: 6,
                                  size: 12,
                                ),
                                const Spacer(),
                                badge('本地预览'),
                              ],
                            ),
                            v6,
                            SelectableText(
                              result['suggestion'],
                              style: style(15, weight: 6),
                            ),
                            if (result['reason'] != null) ...[
                              v6,
                              tx(result['reason'], size: 12, color: muted),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            rule(),
            Container(
              color: plain,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
              child: Row(
                children: [
                  Expanded(
                    child: tx(
                      result == null
                          ? '支持原始链接和带标题的链接。'
                          : mode == PredictionMode.native
                          ? '核对有序消息后发送，不读取其他会话。'
                          : '检索历史后确认发送，真实下一句不会参与预测。',
                      size: 12,
                      color: muted,
                    ),
                  ),
                  if (result != null) ...[
                    link(
                      '仅保存本地建议',
                      () => Navigator.pop(context, {
                        ...result,
                        'onlyLocal': true,
                      }),
                    ),
                    h14,
                  ],
                  link('取消', () => Navigator.pop(context)),
                  h10,
                  btn(
                    '生成预测',
                    LucideIcons.sparkles,
                    result == null
                        ? null
                        : () => Navigator.pop(context, result),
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
