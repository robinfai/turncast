part of 'main.dart';

extension _Hooks on _DashboardState {
  Widget managePanel() {
    final events = (data['rows'] as List).cast<Json>();
    return ListView(
      padding: const EdgeInsets.all(21),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  decoration: box(
                    bg: tint,
                    border: accent.withValues(alpha: .22),
                  ),
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Container(
                        decoration: box(bg: paper, border: edge),
                        padding: const EdgeInsets.all(9),
                        child: Icon(
                          LucideIcons.shieldCheck,
                          size: 18,
                          color: accent,
                        ),
                      ),
                      h14,
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            tx('Stop Hook 管理', size: 14, weight: 7),
                            v6,
                            tx(
                              '只管理 Turncast 的 Stop 命令。暂停后不再记录新回合，已保存的预测会保留。',
                              size: 12,
                              color: muted,
                            ),
                          ],
                        ),
                      ),
                      h10,
                      badge(
                        '不自动执行',
                        icon: LucideIcons.lock,
                        color: accent,
                        bg: paper,
                      ),
                    ],
                  ),
                ),
                v18,
                LayoutBuilder(
                  builder: (_, c) => c.maxWidth < 685
                      ? Column(
                          children: [
                            hookCard(Agent.codex),
                            v12,
                            hookCard(Agent.claude),
                          ],
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: hookCard(Agent.codex)),
                            h14,
                            Expanded(child: hookCard(Agent.claude)),
                          ],
                        ),
                ),
                v18,
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: box(border: edge),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          tx('预测与存储', weight: 6),
                          const Spacer(),
                          badge(
                            autoCodex ? 'DeepSeek 自动预测' : '手动预测',
                            color: green,
                          ),
                        ],
                      ),
                      v12,
                      modePicker(
                        codexMode,
                        (m) => setAutoCodex(autoCodex, mode: m),
                      ),
                      v6,
                      tx(
                        '新回合使用所选模式，粘贴链接时可单独切换。自动预测仅使用 DeepSeek Flash。Claude Code 仅支持手动预测。',
                        size: 12,
                        color: muted,
                      ),
                      v12,
                      Row(
                        children: [
                          Expanded(
                            child: tx('Codex 新回合自动预测', weight: 6, size: 13),
                          ),
                          Switch.adaptive(
                            value: autoCodex,
                            onChanged: setAutoCodex,
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: tx(
                              indexing
                                  ? '正在更新历史索引…'
                                  : memoryCount == null
                                  ? '尚未建立 Codex 历史索引'
                                  : '已索引 $memoryCount 个历史场景',
                              color: muted,
                              size: 12,
                            ),
                          ),
                          btn(
                            '更新索引',
                            LucideIcons.refreshCw,
                            indexing ? null : updateIndex,
                            compact: true,
                          ),
                        ],
                      ),
                      v12,
                      rule(),
                      v12,
                      Row(
                        children: [
                          Expanded(
                            child: tx(
                              '已保存 ${events.length} / 300 条自动预测   ·   ${(data['links'] as List?)?.length ?? 0} / 30 条链接分析',
                              size: 12,
                              color: muted,
                            ),
                          ),
                          btn(
                            '清空记录',
                            LucideIcons.trash2,
                            all.isEmpty && (memoryCount ?? 0) == 0
                                ? null
                                : () async {
                                    if (await confirm(
                                      '清空本地记录？',
                                      '会删除预测、上下文、评价与历史索引，保留原会话和 Hook 设置。下次预测会重建索引。此操作无法撤销。',
                                      '确认清空',
                                      dangerAction: true,
                                    )) {
                                      await change(() {
                                        store.clear();
                                        final file = memoryFile(home);
                                        if (file.existsSync()) {
                                          file.deleteSync();
                                        }
                                        memoryCount = null;
                                      });
                                      if (mounted && all.isEmpty) {
                                        page(manage: true);
                                      }
                                    }
                                  },
                            destructive: true,
                            compact: true,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                v18,
                Container(
                  decoration: box(border: edge),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(15),
                        child: Row(
                          children: [
                            tx('近期 Hook 事件', weight: 6),
                            const Spacer(),
                            tx(
                              '最近 ${events.take(12).length} 条 · 点击查看预测',
                              size: 11,
                              color: muted,
                            ),
                          ],
                        ),
                      ),
                      rule(),
                      Container(
                        color: plain,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 15,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            for (final label in [
                              '时间',
                              'Agent',
                              '项目',
                              '会话 ID',
                              '预测来源',
                            ])
                              Expanded(
                                child: tx(
                                  label,
                                  color: muted,
                                  size: 11,
                                  weight: 6,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (events.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(18),
                          child: tx(
                            '还没有收到 Stop 事件。注册后请在新会话中完成一轮对话。',
                            color: muted,
                          ),
                        ),
                      for (final r in events.take(12)) ...[
                        rule(),
                        Tap(
                          onTap: () => showRow(r),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 15,
                              vertical: 12,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: tx(
                                    stamp(
                                      r['time'],
                                      full: true,
                                    ).substring(5, 16),
                                    size: 11,
                                    mono: true,
                                    color: muted,
                                  ),
                                ),
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: agentBadge(
                                      Agent.values.byName(r['agent']),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: tx(
                                    folder(r['cwd']),
                                    lines: 1,
                                    size: 12,
                                  ),
                                ),
                                Expanded(
                                  child: tx(
                                    shortId(r['session']),
                                    lines: 1,
                                    size: 11,
                                    mono: true,
                                    color: muted,
                                  ),
                                ),
                                Expanded(
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: tx(
                                          r['engine'],
                                          color: muted,
                                          size: 12,
                                          lines: 1,
                                        ),
                                      ),
                                      Icon(
                                        LucideIcons.chevronRight,
                                        size: 14,
                                        color: faint,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget hookCard(Agent a) {
    final state = flags(a);
    final installed = state['installed'] == true,
        paused = state['paused'] == true,
        seen = state['last'] != null;
    final status = !installed
        ? '未注册'
        : paused
        ? '已暂停'
        : seen
        ? '已收到事件'
        : '已注册 · 待验证';
    final rows = (data['rows'] as List).cast<Json>().where(
      (r) => r['agent'] == a.name,
    );
    final expanded = expandedHooks.contains(a);
    final cmd = installed
        ? Registry(home, a).registeredCommand
        : command(home, a);
    Widget metric(String name, String value) => Expanded(
      child: Container(
        decoration: box(bg: plain, border: edge, radius: 8),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            tx(name, color: faint, size: 11),
            v6,
            tx(value, mono: true, size: 12, weight: 6, lines: 1),
          ],
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: box(border: edge, lift: true, radius: 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: box(
                  bg: agentColor(a).withValues(alpha: .08),
                  border: agentColor(a).withValues(alpha: .24),
                ),
                child: Icon(
                  a == Agent.codex
                      ? LucideIcons.terminal
                      : LucideIcons.asterisk,
                  size: 18,
                  color: agentColor(a),
                ),
              ),
              h10,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    tx(
                      a == Agent.codex ? 'Codex CLI' : a.label,
                      size: 15,
                      weight: 7,
                    ),
                    tx('hooks.Stop', mono: true, color: muted, size: 11),
                  ],
                ),
              ),
              badge(
                status,
                color: installed && !paused && seen
                    ? green
                    : installed
                    ? amber
                    : muted,
                rounded: true,
              ),
            ],
          ),
          v12,
          Container(
            decoration: box(bg: plain, border: edge, radius: 8),
            padding: const EdgeInsets.only(left: 10, right: 2),
            child: Row(
              children: [
                Expanded(
                  child: tx(
                    '~/${a.folder}/${a.file}',
                    size: 12,
                    color: muted,
                    mono: true,
                  ),
                ),
                iconBtn('复制配置路径', LucideIcons.copy, () => copy(a.config(home))),
              ],
            ),
          ),
          v12,
          Row(
            children: [
              metric('已保存', '${rows.length}'),
              h6,
              metric('会话数', '${rows.map((r) => r["session"]).toSet().length}'),
              h6,
              metric('最近触发', seen ? stamp(state['last']) : '—'),
            ],
          ),
          v12,
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (installed)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Switch.adaptive(
                      value: !paused,
                      activeTrackColor: primary,
                      onChanged: (v) => change(() => store.pause(a, !v)),
                    ),
                    h6,
                    tx(paused ? '暂停' : '启用', size: 12, color: muted),
                  ],
                )
              else
                btn(
                  '注册 Hook',
                  LucideIcons.plus,
                  () => modify(a, true),
                  filled: true,
                  compact: true,
                ),
              link(
                expanded ? '收起配置' : '查看配置',
                () => update(() {
                  if (expanded) {
                    expandedHooks.remove(a);
                  } else {
                    expandedHooks.add(a);
                  }
                }),
              ),
              if (installed)
                link(
                  '移除注册',
                  () => modify(a, false),
                  color: danger,
                  icon: LucideIcons.trash2,
                ),
            ],
          ),
          if (expanded) ...[
            v12,
            rule(),
            v12,
            SelectableText(cmd, style: style(12, mono: true)),
            v6,
            Row(
              children: [
                link('复制命令', () => copy(cmd), icon: LucideIcons.copy),
                const Spacer(),
                link('检查配置', () async {
                  try {
                    if (!await access(a.name, ask: true)) {
                      toast('未授权读取配置');
                      return;
                    }
                    final found = Registry(home, a).installed();
                    await refresh(force: true);
                    toast(
                      found
                          ? '已找到当前 Stop 命令，请在新会话中验证触发'
                          : '未找到 Turncast 的 Stop 命令',
                    );
                  } catch (_) {
                    toast('无法读取配置，请检查目录权限和格式');
                  }
                }, icon: LucideIcons.search),
              ],
            ),
          ],
          if (a == Agent.codex && installed && !seen) ...[
            v6,
            tx('请在 Codex 的 /hooks 中查看并信任该命令，再开启新会话验证。', size: 12, color: muted),
          ],
        ],
      ),
    );
  }
}
