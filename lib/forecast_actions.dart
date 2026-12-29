part of 'main.dart';

extension _ForecastActions on _DashboardState {
  bool get autoCodex => flags(Agent.codex)['deepSeekSince'] != null;

  Future<void> setAutoCodex(bool value) async {
    if (value &&
        !await confirm(
          '允许 Codex 自动预测？',
          '仅限启用后的新回合。Turncast 会将最多 8 轮可见文本与最多 5 个历史样例（含当时的真实下一句）发送至 api.deepseek.com。完整提示词与筛选后的候选片段以明文保存在本机，供回放核对。使用 deepseek-flash，可能产生费用。不会执行建议。',
          '开启自动预测',
        )) {
      return;
    }
    await change(() => store.setAutomatic(value));
  }

  Future<void> updateIndex() async {
    if (indexing) return;
    if (!await access('codex', ask: true)) {
      toast('未授权读取 .codex');
      return;
    }
    update(() => indexing = true);
    try {
      final n = await compute(rebuildIndex, home);
      if (mounted) {
        update(() => memoryCount = n);
        toast('已索引 $n 个历史场景');
      }
    } catch (_) {
      if (mounted) toast('更新失败，请检查目录权限');
    } finally {
      if (mounted) update(() => indexing = false);
    }
  }

  // The standalone receiver normally runs the job. If the child was unable
  // to start, or only the application has the key, resume the same claim.
  Future<void> drainStops() async {
    if (draining || !mounted || !autoCodex) return;
    draining = true;
    try {
      final key = modelAccess.resolve(automaticApi);
      for (final row in (data['rows'] as List).cast<Json>()) {
        if (!mounted || !autoCodex) break;
        if (!mayResume(data, row, hasKey: key.isNotEmpty)) continue;
        if (row['job'] != 'needsKey' && !await access('codex')) continue;
        await compute(automaticForecast, (
          home: home,
          id: row['id'] as String,
          key: key,
        ));
      }
    } catch (_) {
      if (mounted) toast('自动预测未能完成');
    } finally {
      draining = false;
    }
  }

  Future<void> runForecast(
    Json row, {
    bool comparison = false,
    bool regenerate = false,
  }) async {
    final String id = row['id'];
    if (processing.contains(id)) return;
    if (!isLink(row) &&
        const {'sending', 'preparing', 'queued'}.contains(row['job']) &&
        DateTime.now().millisecondsSinceEpoch -
                (row['jobTime'] ?? row['time']) <
            300000) {
      toast('自动预测正在进行，请稍后对比');
      return;
    }
    processing.add(id);
    update(() => busy = id);
    final bucket = isLink(row) ? 'links' : 'rows';
    Json? find(Json doc) => (doc[bucket] as List? ?? [])
        .cast<Json>()
        .where((v) => v['id'] == id)
        .firstOrNull;
    try {
      Json prepared = row;
      if (regenerate || row['inputHash'] == null) {
        if (row['agent'] == 'codex' && !await access('codex', ask: true)) {
          throw const FormatException('需要授权 .codex 才能读取上下文');
        }
        final ForecastJob job = (
          home: home,
          row: row,
          events: row['agent'] == 'codex'
              ? <Json>[]
              : (data['rows'] as List).cast<Json>(),
        );
        final fields = job.events.isEmpty
            ? await compute(prepareForecast, job)
            : await prepareForecast(job);
        if (!mounted) return;
        if (fields['indexed'] != null) memoryCount = fields['indexed'];
        bool active = false;
        store.change((doc) {
          final original = find(doc);
          if (original == null ||
              !regenerate &&
                  original['primaryModel'] != null &&
                  row['primaryModel'] == null) {
            return;
          }
          if (regenerate) {
            prepared = {...original, ...fields};
          } else {
            original.addAll(fields);
            prepared = original;
          }
          active = true;
        });
        if (!active) throw const FormatException('原记录已更新，请重新选择');
        await refresh(force: true);
      }
      if (!mounted) return;
      final prompt = savedPrompt(prepared);
      final choice = await modelDialog(prompt: prompt, primary: !comparison);
      if (choice == null || !mounted) return;
      final watch = Stopwatch()..start();
      final reply = await widget.requester(
        choice.config,
        choice.key,
        prompt,
        timeout: const Duration(seconds: 100),
      );
      if (!mounted) return;
      bool saved = false;
      store.change((doc) {
        final target = find(doc);
        if (target == null) return;
        if (regenerate) {
          if (target['inputHash'] != row['inputHash'] ||
              target['primaryModel']?['time'] != row['primaryModel']?['time']) {
            return;
          }
          archiveForecast(target);
          for (final field in [
            'conversation',
            'prior',
            'prompt',
            'answer',
            'cutoff',
            'inputHash',
            'snapshot',
            '_candidates',
            'echoesRemoved',
            'memoryVersion',
            'examples',
            'indexed',
            'indexErrors',
          ]) {
            if (prepared.containsKey(field)) target[field] = prepared[field];
          }
        }
        if (target['inputHash'] != prepared['inputHash'] ||
            savedPrompt(target) != prompt) {
          return;
        }
        if (comparison) {
          saveComparison(
            target,
            choice.config,
            reply,
            watch.elapsedMilliseconds,
          );
        } else {
          adoptForecast(
            target,
            choice.config,
            reply,
            watch.elapsedMilliseconds,
            automatic: false,
          );
        }
        saved = true;
      });
      await refresh(force: true);
      toast(saved ? '已完成 · ${choice.config.title}' : '原预测已变更或清除，本次结果未保存');
    } on FormatException catch (e) {
      if (mounted) toast(e.message);
    } on ModelFailure catch (e) {
      if (mounted) toast(e.message);
    } catch (_) {
      if (mounted) toast('读取或保存失败，请检查本机目录权限');
    } finally {
      processing.remove(id);
      if (mounted && busy == id) update(() => busy = processing.firstOrNull);
    }
  }
}
