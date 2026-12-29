part of 'main.dart';

extension _Shell on _DashboardState {
  Widget dragArea() => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onPanStart: (_) => native.invokeMethod('drag'),
    onDoubleTap: () => native.invokeMethod('zoom'),
  );
  Widget topbar() => SizedBox(
    height: 56,
    child: Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(child: dragArea()),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 17),
          child: Row(
            children: [
              if (!hooks)
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 380),
                      child: Container(
                        height: 33,
                        decoration: box(bg: paper, radius: 8, border: edge),
                        child: TextField(
                          controller: search,
                          focusNode: searchFocus,
                          onSubmitted: (s) {
                            if (s.toLowerCase().contains('codex://threads/')) {
                              fromLink(s);
                            }
                          },
                          onChanged: (s) =>
                              filterBy(() => query = s.trim().toLowerCase()),
                          style: style(13),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            filled: false,
                            hintText: '搜索预测、项目、会话 ID 或上下文',
                            hintStyle: style(12, color: faint),
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 7,
                            ),
                            prefixIcon: Icon(
                              LucideIcons.search,
                              size: 15,
                              color: faint,
                            ),
                            prefixIconConstraints: const BoxConstraints(
                              minWidth: 32,
                            ),
                            suffixIconConstraints: const BoxConstraints(
                              maxWidth: 40,
                              minWidth: 30,
                            ),
                            suffixIcon: search.text.isEmpty
                                ? Center(
                                    child: tx('⌘ F', size: 11, color: faint),
                                  )
                                : iconBtn(
                                    '清空搜索',
                                    LucideIcons.x,
                                    () => filterBy(() {
                                      search.clear();
                                      query = '';
                                    }),
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else
                Expanded(child: tx('Agent 接入', weight: 6, size: 15)),
              h10,
              if (MediaQuery.sizeOf(context).width >= 1080) ...[
                badge(
                  '只读预测 · 不自动执行',
                  icon: LucideIcons.lock,
                  color: muted,
                  bg: plain,
                  rounded: true,
                ),
                h10,
              ],
              btn('刷新', LucideIcons.refreshCw, () async {
                await refresh(force: true);
                if (ready && problem.isEmpty) toast('已重新读取本地记录');
              }),
              h10,
              btn('从链接预测', LucideIcons.link2, () => fromLink(), filled: true),
            ],
          ),
        ),
      ],
    ),
  );
  Widget sidebar(double width) {
    final rows = all;
    final paths = <String, int>{};
    for (final r in rows) {
      final p = r['cwd'] as String;
      paths[p] = (paths[p] ?? 0) + 1;
    }
    final enabled = Agent.values
        .where(
          (a) => flags(a)['installed'] == true && flags(a)['paused'] != true,
        )
        .length;
    Widget nav(
      String text,
      Widget leading,
      bool active,
      VoidCallback action, {
      int? count,
      Widget? end,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Container(
        decoration: active ? box(border: edge, radius: 8) : null,
        child: Tap(
          onTap: action,
          child: Padding(
            padding: EdgeInsets.symmetric(
              vertical: active ? 6 : 7,
              horizontal: active ? 8 : 9,
            ),
            child: Row(
              children: [
                SizedBox(width: 15, child: Center(child: leading)),
                h10,
                Expanded(
                  child: tx(
                    text,
                    size: 12.5,
                    weight: active ? 6 : 5,
                    color: active ? ink : muted,
                    lines: 1,
                  ),
                ),
                h6,
                if (count != null)
                  tx(
                    '$count',
                    color: active ? accent : faint,
                    size: 11,
                    weight: 6,
                  ),
                ?end,
              ],
            ),
          ),
        ),
      ),
    );
    Widget section(String name) => Padding(
      padding: const EdgeInsets.fromLTRB(9, 14, 0, 7),
      child: tx(name, size: 11, weight: 6, color: faint),
    );
    return Container(
      color: rail,
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: 38, child: dragArea()),
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 7, 8, 6),
            child: Row(
              children: [
                const Mark(),
                h10,
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      tx('Turncast', size: 16, weight: 7),
                      tx('Agent 输入预测', size: 11, color: muted),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              primary: false,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                section('工作区'),
                nav(
                  '预测记录',
                  Icon(
                    LucideIcons.inbox,
                    size: 15,
                    color: hooks ? muted : accent,
                  ),
                  !hooks,
                  () => page(),
                  count: rows.length,
                ),
                nav(
                  'Hook 管理',
                  Icon(
                    LucideIcons.plug,
                    size: 15,
                    color: hooks ? accent : muted,
                  ),
                  hooks,
                  () => page(manage: true),
                  end: badge('$enabled/2', color: enabled == 0 ? muted : green),
                ),
                nav(
                  '模型设置',
                  Icon(LucideIcons.slidersHorizontal, size: 15, color: muted),
                  false,
                  configureModels,
                ),
                section('按 Agent 筛选'),
                nav(
                  '全部 Agent',
                  dot(accent),
                  !hooks && agent == null,
                  () => filterBy(() {
                    agent = null;
                    hooks = false;
                  }),
                  count: rows.length,
                ),
                for (final a in Agent.values)
                  nav(
                    a.label,
                    dot(agentColor(a)),
                    !hooks && agent == a,
                    () => filterBy(() {
                      hooks = false;
                      agent = a;
                      query = '';
                      search.clear();
                    }),
                    count: rows.where((r) => r['agent'] == a.name).length,
                  ),
                if (paths.isNotEmpty) ...[
                  section('项目目录'),
                  nav(
                    '全部项目',
                    Icon(LucideIcons.folder, size: 14, color: faint),
                    !hooks && project == null,
                    () => filterBy(() {
                      project = null;
                      hooks = false;
                    }),
                    count: paths.length,
                  ),
                  for (final p in paths.entries)
                    Tooltip(
                      key: ValueKey('project-${p.key}'),
                      message: p.key,
                      child: nav(
                        folder(p.key),
                        Icon(LucideIcons.folder, size: 14, color: faint),
                        !hooks && project == p.key,
                        () => filterBy(() {
                          hooks = false;
                          project = p.key;
                        }),
                        count: p.value,
                      ),
                    ),
                ],
              ],
            ),
          ),
          if (ready)
            Padding(
              padding: const EdgeInsets.fromLTRB(11, 9, 11, 0),
              child: summaryCard(rows),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 11, 11),
            child: Row(
              children: [
                dot(ready && problem.isEmpty ? green : faint),
                h6,
                Expanded(
                  child: tx(
                    !ready
                        ? '等待连接'
                        : problem.isEmpty
                        ? '本地记录已连接'
                        : '读取异常',
                    size: 11,
                    color: muted,
                  ),
                ),
                iconBtn(
                  dark ? '切换浅色' : '切换深色',
                  dark ? LucideIcons.sun : LucideIcons.moon,
                  widget.toggleTheme,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget summaryCard(List<Json> rows) {
    final valid = rows.where((r) => r['suggestion'] != '');
    final reviewed = valid.where((r) => reviews.contains(r['review']));
    final count = valid.where(verified).length;
    final exact = reviewed.where((r) => r['review'] == reviews.first).length;
    final total = valid.length;
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: box(border: edge, radius: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: tx('预测核对', color: muted, size: 11, weight: 6)),
              tx('$count / $total', size: 12, weight: 7),
            ],
          ),
          const SizedBox(height: 9),
          LinearProgressIndicator(
            value: total == 0 ? 0 : count / total,
            color: green,
            backgroundColor: edge,
            minHeight: 5,
            borderRadius: BorderRadius.circular(4),
          ),
          v6,
          tx('人工评价 ${reviewed.length}  ·  吻合 $exact', size: 11, color: faint),
        ],
      ),
    );
  }

  Widget empty(IconData icon, String title, String hint, [Widget? action]) =>
      Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: box(bg: tint, radius: 18),
                  child: Icon(icon, size: 27, color: accent),
                ),
                v18,
                tx(title, size: 16, weight: 6),
                v6,
                Text(
                  hint,
                  textAlign: TextAlign.center,
                  style: style(13, color: muted),
                ),
                v18,
                ?action,
              ],
            ),
          ),
        ),
      );
  Widget unlinked() => empty(
    LucideIcons.folderOpen,
    '连接本地记录',
    '请在 ~/Library/Application Support/ 下选择 Turncast 文件夹或其中的 History.turncast。首次使用可新建 Turncast 文件夹。',
    btn('选择记录库', LucideIcons.folderOpen, connect, filled: true),
  );
  Widget noRecords() =>
      query.isNotEmpty || filter != _Filter.all || project != null
      ? empty(
          LucideIcons.search,
          '没有匹配的记录',
          '换个关键词或重置当前筛选。',
          btn('重置筛选', LucideIcons.x, () => page()),
        )
      : empty(
          LucideIcons.messagesSquare,
          '等待新的会话回合',
          'Agent 完成回复后，下一句预测会出现在这里。也可以粘贴 Codex 链接分析已有会话。',
          btn('查看 Hook', LucideIcons.plug, () => page(manage: true)),
        );
}
