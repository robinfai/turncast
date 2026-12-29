part of 'main.dart';

extension _Records on _DashboardState {
  String status(Json r) => r['suggestion'] == ''
      ? '已跳过'
      : r['review'] ?? (verified(r) ? '已核对' : '待核对');
  Color statusColor(String value) => switch (value) {
    '吻合' || '已核对' => green,
    '方向一致' => amber,
    '偏移' => danger,
    _ => muted,
  };
  String dateLabel(Json r) {
    final day = DateTime.fromMillisecondsSinceEpoch(logTime(r));
    final now = DateTime.now();
    if (DateUtils.isSameDay(day, now)) return '今天';
    if (DateUtils.isSameDay(day, DateTime(now.year, now.month, now.day - 1))) {
      return '昨天';
    }
    return '${day.year} 年 ${day.month} 月 ${day.day} 日';
  }

  Widget recordList(List<Json> base, List<Json> rows, Json? active) {
    return ColoredBox(
      color: streamBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 13, 14, 9),
            child: Row(
              children: [
                tx('预测时间流', size: 12, weight: 6, color: muted),
                h6,
                tx('${rows.length} / ${all.length}', size: 11, color: faint),
                const Spacer(),
                if (query.isNotEmpty ||
                    project != null ||
                    agent != null ||
                    filter != _Filter.all)
                  link('重置', () => page(), color: accent)
                else
                  iconBtn(
                    oldestFirst ? '最新优先' : '最早优先',
                    oldestFirst
                        ? LucideIcons.arrowUpWideNarrow
                        : LucideIcons.arrowDownWideNarrow,
                    () => filterBy(() => oldestFirst = !oldestFirst),
                    size: 18,
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 9, 10),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  for (final f in _Filter.values)
                    Container(
                      decoration: f == filter
                          ? box(border: edge, radius: 7)
                          : null,
                      child: Tap(
                        onTap: () => filterBy(() => filter = f),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            vertical: f == filter ? 4 : 5,
                            horizontal: f == filter ? 8 : 9,
                          ),
                          child: tx(
                            f == _Filter.all
                                ? f.title
                                : '${f.title} ${base.where((r) => matches(r, f)).length}',
                            color: f == filter ? ink : muted,
                            size: 12,
                            weight: f == filter ? 6 : 5,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          rule(),
          Expanded(
            child: rows.isEmpty
                ? Center(child: tx('暂无记录', size: 12, color: faint))
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(10, 3, 10, 12),
                    controller: timeline,
                    itemCount: rows.length,
                    itemBuilder: (_, i) {
                      final r = rows[i];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (i == 0 || dateLabel(rows[i - 1]) != dateLabel(r))
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 11, 4, 8),
                              child: Row(
                                children: [
                                  tx(
                                    dateLabel(r),
                                    size: 11,
                                    color: faint,
                                    weight: 5,
                                  ),
                                  h10,
                                  Expanded(child: rule()),
                                ],
                              ),
                            ),
                          recordTile(r, active?['id'] == r['id']),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget recordTile(Json r, bool current) {
    final a = Agent.values.byName(r['agent']);
    final title = r['suggestion'] as String;
    final t = stamp(logTime(r), full: true).substring(11, 16);
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      decoration: box(
        border: current ? accent.withValues(alpha: .52) : edge,
        lift: current,
      ),
      child: Stack(
        children: [
          if (current)
            Positioned(
              top: 10,
              left: 0,
              bottom: 10,
              width: 3,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [accent, const Color(0xff16c4e7)],
                  ),
                ),
              ),
            ),
          Tap(
            key: ValueKey('record-${r["id"]}'),
            onTap: () => selectId(r['id']),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 10, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 115),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: agentBadge(a),
                        ),
                      ),
                      h6,
                      Expanded(
                        child: tx(
                          folder(r['cwd']),
                          size: 12,
                          weight: 6,
                          mono: true,
                          lines: 1,
                        ),
                      ),
                      h6,
                      tx(t, size: 11, color: faint),
                    ],
                  ),
                  v6,
                  tx(
                    title == '' ? '本轮已跳过敏感内容' : title,
                    lines: 2,
                    size: 13,
                    weight: 5,
                  ),
                  v6,
                  Row(
                    children: [
                      Expanded(
                        child: tx(
                          isNative(r)
                              ? 'Native · ${shortId(r["session"])}'
                              : shortId(r['session']),
                          color: muted,
                          mono: true,
                          size: 11,
                          lines: 1,
                        ),
                      ),
                      if (isLink(r)) ...[
                        Icon(LucideIcons.link2, size: 13, color: blue),
                        h6,
                      ],
                      badge(
                        status(r),
                        color: statusColor(status(r)),
                        rounded: true,
                      ),
                      if (title.isNotEmpty)
                        iconBtn(
                          '复制预测',
                          LucideIcons.copy,
                          () => copy(title),
                          size: 25,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget detail(Json r) {
    final a = Agent.values.byName(r['agent']);
    final canPredict = r['suggestion'] != '';
    final count = (r['examples'] as List).length;
    return SingleChildScrollView(
      key: ValueKey(r['id']),
      primary: false,
      padding: EdgeInsets.fromLTRB(
        MediaQuery.sizeOf(context).width < 1140 ? 15 : 23,
        16,
        19,
        30,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (_, c) => Wrap(
              spacing: 8,
              runSpacing: 7,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                agentBadge(a),
                Tooltip(
                  message: r['cwd'],
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: c.maxWidth * .36),
                    child: badge(
                      folder(r['cwd']),
                      color: ink,
                      bg: plain,
                      icon: LucideIcons.folder,
                    ),
                  ),
                ),
                Tooltip(
                  message: '复制完整会话 ID',
                  child: Tap(
                    onTap: () => copy(r['session']),
                    child: badge(
                      shortId(r['session']),
                      color: muted,
                      bg: plain,
                      icon: LucideIcons.copy,
                    ),
                  ),
                ),
                tx(
                  isLink(r) ? '链接 · 第 ${r["index"]} 轮' : 'Stop Hook',
                  size: 11,
                  color: isLink(r) ? blue : muted,
                ),
                tx(stamp(r['time'], full: true), color: faint, size: 11),
              ],
            ),
          ),
          v12,
          heroPanel(r),
          v12,
          if (canPredict) ...[verificationPanel(r), v18],
          SingleChildScrollView(
            key: tabAnchor,
            scrollDirection: Axis.horizontal,
            primary: false,
            child: Row(
              children: [
                for (final item in _Tab.values)
                  Container(
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          width: 2,
                          color: item == tab ? accent : Colors.transparent,
                        ),
                      ),
                    ),
                    child: Tap(
                      onTap: () => switchTab(r, item),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 7, 10, 9),
                        child: Row(
                          children: [
                            tx(
                              item.title,
                              size: 12.5,
                              color: tab == item ? ink : muted,
                              weight: 6,
                            ),
                            if (item == _Tab.similar ||
                                item == _Tab.meta ||
                                item == _Tab.cloud && r['cloud'] != null ||
                                item == _Tab.context && r['prior'] != null) ...[
                              h6,
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                decoration: box(
                                  bg: item == tab ? tint : plain,
                                  radius: 8,
                                ),
                                child: tx(
                                  switch (item) {
                                    _Tab.similar => '$count',
                                    _Tab.meta => 'JSON',
                                    _Tab.cloud => '已对比',
                                    _Tab.context =>
                                      isNative(r) && r['conversation'] != null
                                          ? '${r["conversation"].length} 条'
                                          : '${r["prior"].length + 1} 轮',
                                  },
                                  size: 10,
                                  color: item == tab ? accent : muted,
                                  weight: 6,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          rule(),
          v12,
          switch (tab) {
            _Tab.context => conversation(r, a),
            _Tab.cloud => comparePanel(r),
            _Tab.similar => memoryPanel(r),
            _Tab.meta => metadata(r),
          },
        ],
      ),
    );
  }

  Widget heroPanel(Json r) {
    final text = r['suggestion'] as String;
    final stage = r['job'];
    final working =
        processing.contains(r['id']) ||
        (const {'queued', 'preparing', 'sending'}.contains(stage) &&
            DateTime.now().millisecondsSinceEpoch -
                    (r['jobTime'] ?? r['time']) <
                300000);
    final why = working
        ? (processing.contains(r['id']) ? '正在准备或请求模型预测。' : '正在处理新回合，先显示本地建议。')
        : stage == 'needsKey'
        ? '等待 DeepSeek 密钥，可在模型设置中输入。'
        : r['jobError'] ??
              r['reason'] ??
              (r['engine'] == '动态记忆'
                  ? '参考了其他会话中相似任务的后续输入。'
                  : '根据本轮的用户输入和回复，匹配当前任务阶段的本地规则。');
    return Container(
      decoration: box(border: edge, radius: 14, lift: true),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 3,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  primary,
                  const Color(0xff22d3ee),
                  const Color(0xff22d3ee).withValues(alpha: .12),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(17, 15, 17, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 9,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Mark(size: 16),
                        h6,
                        tx('下一句预测', size: 12.5, color: accent, weight: 6),
                      ],
                    ),
                    badge(r['engine'], color: muted, bg: plain),
                    if (r['agent'] == 'codex')
                      badge(PredictionMode.of(r).label, color: accent),
                    if (isNative(r) && r['conversation'] != null)
                      tx(
                        '有序消息 ${r["conversation"].length} 条',
                        size: 11,
                        color: faint,
                      )
                    else if (r['prior'] != null)
                      tx(
                        '上下文 ${r["prior"].length + 1} 轮',
                        size: 11,
                        color: faint,
                      ),
                  ],
                ),
                v12,
                SelectableText(
                  text.isEmpty
                      ? (r['primaryModel'] == null
                            ? '本轮包含敏感内容，已跳过预测。'
                            : '模型选择不提供建议。')
                      : text,
                  style: style(17, weight: 6),
                ),
                if (text.isNotEmpty) ...[
                  v12,
                  Container(
                    decoration: box(bg: plain, border: edge, radius: 8),
                    padding: const EdgeInsets.all(10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(LucideIcons.sparkles, size: 15, color: blue),
                        h6,
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '预测依据  ',
                                  style: style(12, weight: 6),
                                ),
                                TextSpan(
                                  text: why,
                                  style: style(12, color: muted),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  v12,
                  Wrap(
                    spacing: 8,
                    runSpacing: 7,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      btn(
                        '复制建议',
                        LucideIcons.copy,
                        () => copy(text),
                        filled: true,
                      ),
                      if (r['primaryModel'] == null)
                        btn(
                          working
                              ? '预测中…'
                              : isNative(r)
                              ? 'Native 预测'
                              : '动态预测',
                          LucideIcons.sparkles,
                          working ? null : () => runForecast(r),
                        ),
                      btn(
                        '查看模型对比',
                        LucideIcons.columns2,
                        () => switchTab(r, _Tab.cloud, reveal: true),
                      ),
                      link('复制会话 ID', () => copy(r['session'])),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget verificationPanel(Json r) {
    final reply = actual(r);
    final grade = r['review'];
    return Container(
      decoration: box(border: edge),
      padding: const EdgeInsets.fromLTRB(15, 11, 15, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  tx('实际下一句核对', weight: 6, size: 12.5),
                  h10,
                  badge(
                    status(r),
                    color: statusColor(status(r)),
                    rounded: true,
                  ),
                ],
              ),
              if (reply != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    link(
                      highlight ? '关闭差异高亮' : '显示差异高亮',
                      () => update(() => highlight = !highlight),
                      color: highlight ? accent : muted,
                    ),
                    iconBtn('复制实际输入', LucideIcons.copy, () => copy(reply)),
                  ],
                )
              else if (isLink(r))
                btn(
                  lookingUp == r['id'] ? '读取中…' : '核对下一句',
                  LucideIcons.eye,
                  lookingUp != null
                      ? null
                      : () async {
                          await compareAnswer(r);
                        },
                  compact: true,
                ),
            ],
          ),
          if (reply == null) ...[
            v6,
            tx(
              isLink(r)
                  ? '按需从原会话读取下一轮输入，仅供本次核对。'
                  : '同一会话再完成一轮后，若能读取实际输入，将自动显示在这里。',
              color: muted,
              size: 12,
            ),
          ] else ...[
            v6,
            Container(
              padding: const EdgeInsets.all(11),
              decoration: box(bg: plain, border: edge, radius: 8),
              child: highlight
                  ? SelectableText.rich(
                      TextSpan(
                        style: style(13),
                        children: [
                          for (final part in alignWords(r['suggestion'], reply))
                            TextSpan(
                              text: part.text,
                              style: TextStyle(
                                color: part.shared ? green : accent,
                                backgroundColor: (part.shared ? green : accent)
                                    .withValues(alpha: dark ? 0.17 : .095),
                              ),
                            ),
                        ],
                      ),
                    )
                  : SelectableText(reply, style: style(13)),
            ),
            v6,
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              runSpacing: 5,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (highlight)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      dot(green),
                      h6,
                      tx('重合', size: 11, color: muted),
                      h10,
                      dot(accent),
                      h6,
                      tx('新增或改写', size: 11, color: muted),
                    ],
                  ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    tx('人工判定', size: 11, color: faint),
                    h6,
                    for (final label in reviews)
                      Tap(
                        onTap: () => annotate(r, 'review', label),
                        radius: 6,
                        color: grade == label
                            ? statusColor(label).withValues(alpha: .12)
                            : Colors.transparent,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: 5,
                            horizontal: 7,
                          ),
                          child: tx(
                            label,
                            color: grade == label ? statusColor(label) : muted,
                            size: 12,
                            weight: 6,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // Render a small, noninteractive Markdown subset. Conversation text must
  // never initiate navigation, load remote images, or execute embedded HTML.
  TextSpan transcriptSpan(String text) {
    final spans = <InlineSpan>[];
    final patterns = RegExp(
      r'```[\s\S]*?```|^#{1,6} [^\n]+|\*\*[^*\n]+\*\*|`[^`\n]+`|^[-*] ',
      multiLine: true,
    );
    int start = 0;
    for (final m in patterns.allMatches(text)) {
      if (start < m.start) {
        spans.add(TextSpan(text: text.substring(start, m.start)));
      }
      final token = m[0]!;
      if (token.startsWith('#')) {
        spans.add(
          TextSpan(
            text: token.substring(token.indexOf(' ') + 1).replaceAll('**', ''),
            style: style(14, weight: 7),
          ),
        );
      } else if (token.startsWith('**')) {
        spans.add(
          TextSpan(
            text: token.substring(2, token.length - 2),
            style: style(13, weight: 7),
          ),
        );
      } else if (token.startsWith('`')) {
        final n = token.startsWith('```') ? 3 : 1;
        spans.add(
          TextSpan(
            text: token.substring(n, token.length - n),
            style: style(12, mono: true).copyWith(backgroundColor: plain),
          ),
        );
      } else {
        spans.add(
          TextSpan(
            text: '•  ',
            style: style(13, color: accent),
          ),
        );
      }
      start = m.end;
    }
    spans.add(TextSpan(text: text.substring(start)));
    return TextSpan(children: spans, style: style(13));
  }

  Widget conversation(Json r, Agent a) {
    Widget bubble(bool user, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 27,
            height: 27,
            alignment: Alignment.center,
            decoration: box(
              bg: user ? tint : agentColor(a).withValues(alpha: .09),
              radius: 8,
              border: (user ? accent : agentColor(a)).withValues(alpha: .25),
            ),
            child: user
                ? tx('你', size: 12, weight: 6, color: accent)
                : Icon(
                    a == Agent.codex
                        ? LucideIcons.terminal
                        : LucideIcons.asterisk,
                    size: 15,
                    color: agentColor(a),
                  ),
          ),
          h10,
          Expanded(
            child: Container(
              decoration: box(bg: user ? plain : paper, border: edge),
              padding: const EdgeInsets.fromLTRB(13, 11, 13, 13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  tx(
                    user ? '你的输入' : '${a.label} 的回复',
                    color: muted,
                    size: 11.5,
                    weight: 6,
                  ),
                  v6,
                  SelectableText.rich(transcriptSpan(text)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    final prev = (r['prior'] as List?) ?? [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isNative(r) && r['conversation'] != null) ...[
          if (r['trimmed'] == true) tx('仅保留最近 64,000 字符以内的可见消息', color: muted),
          ExpansionTile(
            title: tx(
              '按原顺序查看 ${r["conversation"].length} 条消息',
              weight: 6,
              color: muted,
            ),
            tilePadding: EdgeInsets.zero,
            children: [
              for (final m in r['conversation'])
                bubble(m['role'] == 'user', m['content']),
            ],
          ),
        ] else if (prev.isNotEmpty)
          ExpansionTile(
            title: tx('预测使用的前 ${prev.length} 轮', weight: 6, color: muted),
            tilePadding: EdgeInsets.zero,
            children: [
              for (final p in prev) ...[
                if (p['user'] != '') bubble(true, p['user']),
                if (p['assistant'] != '') bubble(false, p['assistant']),
              ],
            ],
          ),
        if (r['prompt'] != '') bubble(true, r['prompt']),
        if (r['answer'] != '') bubble(false, r['answer']),
        if (r['prompt'] == '' && r['answer'] == '')
          tx('本轮没有可显示的上下文。', color: muted),
        Center(
          child: badge(
            r['primaryModel']?['automatic'] == true
                ? 'Stop 事件 · DeepSeek 自动预测'
                : r['primaryModel'] != null
                ? '已确认模型预测'
                : isLink(r)
                ? '从本机会话生成'
                : 'Stop 事件触发',
            icon: LucideIcons.zap,
            rounded: true,
          ),
        ),
      ],
    );
  }

  Widget comparePanel(Json r) {
    if (r['suggestion'] == '') return tx('本轮已跳过，无法发送对比。', color: muted);
    final latest = latestComparison(r);
    final cloud = latest?['text'] as String?;
    final history = priorComparisons(r);
    final current = models.current;
    final waiting = busy == r['id'];
    Widget card(bool local) {
      final title = local
          ? (r['primaryModel']?['model'] ?? 'Turncast · ${r["engine"]}')
          : latest == null
          ? current.title
          : modelTitle(latest);
      final text = local ? r['suggestion'] as String : cloud;
      final id = local ? 'local' : 'cloud';
      final chosen = r['preference'] == id;
      return Container(
        width: double.infinity,
        decoration: box(border: chosen ? accent : edge),
        padding: const EdgeInsets.all(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (local)
                  const Mark(size: 16)
                else
                  Icon(LucideIcons.cloud, color: accent, size: 16),
                h6,
                Expanded(child: tx(title, size: 12, weight: 6)),
                if (text != null)
                  iconBtn('复制$title', LucideIcons.copy, () => copy(text)),
              ],
            ),
            v12,
            if (!local && latest?['protocol'] != null) ...[
              tx(
                '${latest!["protocol"]}  ·  ${latest["elapsedMs"]} ms',
                color: muted,
                size: 11,
                lines: 2,
              ),
              tx(
                '${latest["host"]}  ·  ${stamp(latest["time"], full: true)}',
                color: faint,
                size: 11,
              ),
              v12,
            ],
            if (text != null)
              SelectableText(
                text.isEmpty ? '模型未给出建议' : text,
                style: style(13, weight: 5),
              )
            else
              tx('尚未生成。确认待发送的文本后，使用相同的上下文做一次独立预测。', color: muted, size: 12),
            if (cloud != null) ...[
              v12,
              Align(
                alignment: Alignment.centerLeft,
                child: btn(
                  chosen ? '已标记更佳' : '标记更佳',
                  LucideIcons.check,
                  () => annotate(r, 'preference', id),
                  filled: chosen,
                  compact: true,
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: box(bg: plain, border: edge, radius: 9),
          padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    tx('默认 · ${current.title}', weight: 6, size: 12, lines: 2),
                    tx(current.wire.label, size: 11, color: muted),
                  ],
                ),
              ),
              link(
                '更换模型',
                configureModels,
                icon: LucideIcons.slidersHorizontal,
                color: accent,
              ),
            ],
          ),
        ),
        v12,
        LayoutBuilder(
          builder: (_, c) => c.maxWidth >= 540
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: card(true)),
                    h10,
                    Expanded(child: card(false)),
                  ],
                )
              : Column(children: [card(true), v12, card(false)]),
        ),
        v12,
        Row(
          children: [
            Expanded(
              child: tx('仅发送确认的预测上下文，排除本轮真实下一句。', color: muted, size: 11.5),
            ),
            h10,
            btn(
              waiting
                  ? '正在预测…'
                  : cloud == null
                  ? '选择并对比'
                  : '再次对比',
              LucideIcons.cloud,
              busy == null ? () => askCloud(r) : null,
              filled: cloud == null,
            ),
          ],
        ),
        if (history.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: tx('此前的对比 · ${history.length}', weight: 6),
            children: [
              for (final old in history)
                Container(
                  margin: const EdgeInsets.only(bottom: 9),
                  padding: const EdgeInsets.all(12),
                  decoration: box(border: edge),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: tx(modelTitle(old), weight: 6, size: 12),
                          ),
                          if (old['preference'] != null)
                            badge(
                              old['preference'] == 'cloud' ? '模型更佳' : '本地更佳',
                              color: green,
                            ),
                          iconBtn(
                            '复制该结果',
                            LucideIcons.copy,
                            () => copy(old['text']),
                          ),
                        ],
                      ),
                      if (old['protocol'] != null)
                        tx(
                          '${old['protocol']} · ${old['host']} · ${stamp(old["time"], full: true)}',
                          color: muted,
                          size: 11,
                        ),
                      v6,
                      SelectableText(old['text'], style: style(13)),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget memoryPanel(Json r) {
    if (isNative(r)) {
      return empty(LucideIcons.history, 'Native 仅使用当前会话', '此模式不会检索其他会话的历史样例。');
    }
    final examples = (r['examples'] as List).cast<Json>();
    if (examples.isEmpty) {
      return empty(
        LucideIcons.history,
        '暂无相似历史',
        '只检索该 Agent 在预测时点之前、已有真实后续输入的其他会话。',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final e in examples)
          Container(
            padding: const EdgeInsets.all(14),
            margin: const EdgeInsets.only(bottom: 10),
            decoration: box(border: edge),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 4,
                  children: [
                    badge(shortId(e['session']), bg: plain, color: muted),
                    tx(stamp(e['time'], full: true), size: 11, color: faint),
                    link(
                      '复制下一句',
                      () => copy(e['next']),
                      icon: LucideIcons.copy,
                    ),
                  ],
                ),
                v6,
                if (e['user'] != null) ...[
                  tx('当时的请求', color: muted, size: 12),
                  v6,
                  SelectableText(e['user'], style: style(13)),
                  v12,
                ],
                tx('当时的回复', color: muted, size: 12),
                v6,
                SelectableText(e['answer'], style: style(13)),
                v12,
                tx('当时实际输入的下一句', color: green, size: 12),
                v6,
                SelectableText(e['next'], style: style(13, weight: 6)),
              ],
            ),
          ),
      ],
    );
  }

  Widget metadata(Json r) {
    final info = <String, String>{
      '会话 ID': r['session'],
      '工作目录': r['cwd'],
      '触发来源': isLink(r)
          ? 'Codex 会话链接'
          : '${Agent.values.byName(r["agent"]).label} Stop Hook',
      '回合 ID': r['turn'] ?? '',
      '完成时间': stamp(r['time'], full: true),
      if (isLink(r)) '分析时间': stamp(r['savedAt'], full: true),
      if (r['actualAt'] != null) '输入记录时间': stamp(r['actualAt'], full: true),
      if (r['unverifiedNext'] == true) '核对状态': '无法确认相邻回合，已跳过回填',
      if (r['agent'] == 'codex') '预测模式': PredictionMode.of(r).label,
      if (r['snapshot'] != null && isNative(r))
        '消息快照': '${r["conversation"].length} 条 · 按角色与顺序保存',
      if (r['snapshot'] != null && !isNative(r))
        '检索快照': '${r["snapshot"]["pool"].length} 条候选 · v${r["memoryVersion"]}',
      if (r['inputHash'] != null) '输入摘要': r['inputHash'],
      if ((r['echoesRemoved'] ?? 0) > 0) '引用过滤': '已省略前次预测原文',
    };
    final json = const JsonEncoder.withIndent('  ').convert({
      for (final k in [
        'agent',
        'session',
        'cwd',
        'turn',
        'source',
        'index',
        'time',
        'savedAt',
        'engine',
        'inputHash',
        'mode',
        'trimmed',
        'memoryVersion',
        'echoesRemoved',
        'primaryModel',
        'cloudMeta',
        'review',
        'preference',
      ])
        if (r[k] != null) k: r[k],
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final e in info.entries)
          if (e.value != '')
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(width: 90, child: tx(e.key, color: muted, size: 12)),
                  Expanded(
                    child: SelectableText(
                      e.value,
                      style: style(12, mono: true),
                    ),
                  ),
                  iconBtn('复制${e.key}', LucideIcons.copy, () => copy(e.value)),
                ],
              ),
            ),
        v12,
        Row(
          children: [
            tx('记录元数据', weight: 6),
            const Spacer(),
            link('复制 JSON', () => copy(json), icon: LucideIcons.copy),
          ],
        ),
        v6,
        Container(
          decoration: box(bg: plain, border: edge),
          padding: const EdgeInsets.all(14),
          child: SelectableText(json, style: style(12, mono: true)),
        ),
      ],
    );
  }
}
