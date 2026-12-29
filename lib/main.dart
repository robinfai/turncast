import 'dart:async';
import 'dart:convert';
import 'core/diff.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'core/history.dart';
import 'core/forecast.dart';
import 'core/mode.dart';
import 'core/automatic.dart';
import 'core/memory.dart';
import 'core/snapshot.dart';
import 'core/thread.dart';
import 'link_dialog.dart';
import 'core/registry.dart';
import 'remote.dart';
import 'model_config.dart';
import 'model_dialog.dart';
import 'comparisons.dart';
import 'ui.dart';
part 'panels.dart';
part 'forecast_actions.dart';
part 'records.dart';
part 'hooks.dart';

const native = MethodChannel('turncast/window');
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dark = await native.invokeMethod<bool>('isDark') ?? false;
  runApp(Turncast(initialDark: dark));
}

class Turncast extends StatefulWidget {
  const Turncast({
    super.key,
    this.testHome,
    this.initialDark = false,
    this.requester = requestPrediction,
  });
  final ModelRequester requester;
  final String? testHome;
  final bool initialDark;
  @override
  State<Turncast> createState() => _TurncastState();
}

class _TurncastState extends State<Turncast> {
  late bool dark = widget.initialDark;
  void toggle() {
    setState(() => dark = !dark);
    if (widget.testHome == null) native.invokeMethod<void>('setDark', dark);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Turncast',
    theme: appTheme(Brightness.light),
    darkTheme: appTheme(Brightness.dark),
    themeMode: dark ? ThemeMode.dark : ThemeMode.light,
    themeAnimationDuration: Duration.zero,
    home: Dashboard(
      testHome: widget.testHome,
      toggleTheme: toggle,
      requester: widget.requester,
    ),
  );
}

class Dashboard extends StatefulWidget {
  const Dashboard({
    super.key,
    this.testHome,
    required this.toggleTheme,
    required this.requester,
  });
  final ModelRequester requester;
  final String? testHome;
  final VoidCallback toggleTheme;
  @override
  State<Dashboard> createState() => _DashboardState();
}

enum _Filter {
  all('全部'),
  pending('待核对'),
  verified('已核对'),
  link('链接');

  const _Filter(this.title);
  final String title;
}

enum _Tab {
  context('原对话上下文'),
  cloud('模型对比'),
  similar('相似历史'),
  meta('会话与事件');

  const _Tab(this.title);
  final String title;
}

const reviews = ['吻合', '方向一致', '偏移'];
int logTime(Json row) => row['savedAt'] ?? row['time'];

class _DashboardState extends State<Dashboard> with Components {
  ModelSettings models = ModelSettings();
  int? memoryCount;
  bool indexing = false;
  final Set<String> processing = {};
  bool draining = false;
  late final ModelAccess modelAccess = ModelAccess(
    environment: widget.testHome == null ? null : {},
  );
  final searchFocus = FocusNode();
  final timeline = ScrollController();
  final linkAnswers = <String, String>{};
  final expandedHooks = <Agent>{};
  String? project, lookingUp;
  _Filter filter = _Filter.all;
  _Tab tab = _Tab.context;
  bool highlight = true, oldestFirst = false;
  final tabAnchor = GlobalKey();
  void switchTab(Json row, _Tab item, {bool reveal = false}) {
    setState(() {
      selected = row['id'];
      tab = item;
    });
    if (reveal) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = tabAnchor.currentContext;
        if (target != null && target.mounted) {
          Scrollable.ensureVisible(
            target,
            alignment: 0.08,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  bool isLink(Json r) => r['source'] == 'link';
  String? actual(Json r) => isLink(r) ? linkAnswers[r['id']] : r['actual'];
  bool verified(Json r) => actual(r) != null || r['review'] != null;
  void update(VoidCallback action) => setState(action);
  void toTop() {
    if (timeline.hasClients) timeline.jumpTo(0);
  }

  String home = '', problem = '', query = '';
  String? selected, busy;
  final search = TextEditingController();
  Json data = {'agents': <String, dynamic>{}, 'rows': <dynamic>[]};
  Agent? agent;
  bool hooks = false, ready = false, checking = false;
  int revision = -1;
  Timer? timer;
  History get store => History(libraryPath(home));
  List<Json> get all =>
      [
        ...(data['rows'] as List).cast<Json>(),
        ...((data['links'] ?? []) as List).cast<Json>(),
      ]..sort(
        (a, b) => ((b['savedAt'] ?? b['time']) as int).compareTo(
          (a['savedAt'] ?? a['time']) as int,
        ),
      );
  Json flags(Agent a) => History.state(data, a);
  List<Json> get filtered => all
      .where(
        (r) =>
            (agent == null || r['agent'] == agent!.name) &&
            (project == null || r['cwd'] == project) &&
            (query.isEmpty ||
                [
                  'session',
                  'agent',
                  'cwd',
                  'suggestion',
                  'cloud',
                  'cloudMeta',
                  'previousModels',
                  'prompt',
                  'answer',
                  'engine',
                  'turn',
                ].any(
                  (k) => r[k]?.toString().toLowerCase().contains(query) == true,
                ) ||
                Agent.values
                    .byName(r['agent'])
                    .label
                    .toLowerCase()
                    .contains(query) ||
                (actual(r)?.toLowerCase().contains(query) ?? false) ||
                (r['prior']?.toString().toLowerCase().contains(query) ??
                    false)),
      )
      .toList();
  bool matches(Json r, _Filter f) => switch (f) {
    _Filter.all => true,
    _Filter.link => isLink(r),
    _Filter.pending => r['suggestion'] != '' && !verified(r),
    _Filter.verified => verified(r) && r['suggestion'] != '',
  };
  void filterBy(VoidCallback action) {
    toTop();
    setState(() {
      action();
      selected = null;
      tab = _Tab.context;
    });
  }

  Future<void> annotate(Json row, String field, String value) async {
    final clear = row[field] == value;
    await change(
      () => store.change((doc) {
        final rows = (doc[isLink(row) ? 'links' : 'rows'] as List).cast<Json>();
        final current = rows.firstWhere((r) => r['id'] == row['id']);
        if (clear) {
          current.remove(field);
        } else {
          current[field] = value;
        }
      }),
    );
  }

  @override
  void initState() {
    super.initState();
    setup();
  }

  Future<void> setup() async {
    try {
      home = widget.testHome ?? (await native.invokeMethod<String>('home'))!;
    } catch (_) {
      if (mounted) setState(() => problem = '无法连接本机的文件选择器，请重新打开应用。');
      return;
    }
    if (!mounted) return;
    if (widget.testHome == null) {
      try {
        models = ModelSettings.load(
          await native.invokeMethod<String>('loadModels'),
        );
      } catch (_) {
        toast('模型设置无法读取，请检查模型配置');
      }
    }
    await refresh(force: true);
    if (mounted && widget.testHome == null) {
      native.setMethodCallHandler((call) async {
        if (call.method == 'showModelSettings') openModelSettings();
      });
      timer = Timer.periodic(const Duration(milliseconds: 1200), (_) {
        refresh();
        drainStops();
      });
      if (await native.invokeMethod<bool>('openSettingsOnLaunch') == true &&
          mounted) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => openModelSettings(),
        );
        WidgetsBinding.instance.scheduleFrame();
      }
    }
  }

  void openModelSettings() {
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      configureModels();
    }
  }

  @override
  void dispose() {
    if (widget.testHome == null) native.setMethodCallHandler(null);
    timer?.cancel();
    searchFocus.dispose();
    timeline.dispose();
    search.dispose();
    super.dispose();
  }

  Future<bool> access(String key, {bool ask = false}) async {
    if (widget.testHome != null) return true;
    if (await native.invokeMethod<bool>('restore', key) == true) return true;
    return ask && await native.invokeMethod<bool>('choose', key) == true;
  }

  Future<void> refresh({bool force = false}) async {
    if (checking || !mounted || home.isEmpty) return;
    checking = true;
    try {
      final ok = ready || await access('history');
      if (!ok || !mounted) return;
      if (!Directory(store.path).existsSync()) {
        throw const FormatException('请重新打开记录目录');
      }
      final m = store.file.statSync().modified.microsecondsSinceEpoch;
      if (!force && ready && m == revision && problem.isEmpty) return;
      final doc = store.read();
      if (force) {
        for (final a in Agent.values) {
          if (await access(a.name)) {
            final installed = Registry(home, a).installed();
            if (installed != (History.state(doc, a)['installed'] == true)) {
              store.mark(a, installed);
            }
          }
        }
      }
      if (!mounted) return;

      final doc2 = force ? store.read() : doc;
      setState(() {
        ready = true;
        problem = '';
        revision = m;
        data = doc2;
        final ids = all.map((r) => r['id']).toSet();
        linkAnswers.removeWhere((id, _) => !ids.contains(id));
        if (!ids.contains(selected)) selected = null;
      });
      if (memoryCount == null && memoryFile(home).existsSync()) {
        try {
          memoryCount = indexedPool(
            jsonDecode(memoryFile(home).readAsStringSync()),
          ).length;
        } catch (_) {
          memoryCount = null;
        }
      }
      if (widget.testHome == null) unawaited(drainStops());
    } catch (e) {
      if (mounted) setState(() => problem = '读取失败，请检查目录权限和配置格式。');
    } finally {
      checking = false;
    }
  }

  Future<void> connect() async {
    if (await native.invokeMethod<bool>('choose', 'history') == true) {
      await refresh(force: true);
    }
  }

  void toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
          width: 335,
          backgroundColor: ink,
          content: Text(msg, style: TextStyle(color: paper)),
        ),
      );
  }

  void copy(String s) {
    Clipboard.setData(ClipboardData(text: s));
    toast('已复制到剪贴板');
  }

  Future<bool> confirm(
    String title,
    String message,
    String ok, {
    bool dangerAction = false,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: tx(title, size: 18, weight: 6),
          content: SizedBox(
            width: 420,
            child: tx(message, size: 14, color: muted),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            btn(
              ok,
              dangerAction ? LucideIcons.trash2 : LucideIcons.check,
              () => Navigator.pop(ctx, true),
              filled: !dangerAction,
              destructive: dangerAction,
            ),
          ],
        ),
      ) ==
      true;
  Future<void> modify(Agent a, bool enable) async {
    final reg = Registry(home, a);
    final tip = a == Agent.codex && enable
        ? '\n\n注册后需在 Codex 的 /hooks 中检查并信任这一条命令。'
        : '';
    if (!await confirm(
      '${enable ? "注册" : "移除"} ${a.label} Stop hook',
      '只会${enable ? "添加" : "移除"} Turncast 的命令，原有条目会保留。请选择 ${a.folder} 目录以授权修改 ${a.file}。\n\n${enable ? reg.cmd : reg.registeredCommand}$tip',
      enable ? '继续注册' : '移除',
      dangerAction: !enable,
    )) {
      return;
    }
    try {
      if (!await access(a.name, ask: true)) {
        toast('未授权指定的配置目录，未修改');
        return;
      }
      reg.setInstalled(enable);
      store.mark(a, enable);
      await refresh(force: true);
      toast(enable ? '已注册，请在新会话中验证' : '已移除 Turncast 的注册');
    } catch (e) {
      toast(e is FormatException ? e.message : '写入失败，请确认配置格式和目录权限');
    }
  }

  Future<void> change(VoidCallback fn) async {
    try {
      fn();
      await refresh(force: true);
    } catch (e) {
      toast('保存失败，请检查目录权限');
    }
  }

  Future<void> compareAnswer(Json row) async {
    if (lookingUp != null) return;
    setState(() => lookingUp = row['id']);
    try {
      if (!await access('codex', ask: true)) {
        toast('未授权读取原对话');
        return;
      }
      final answer = await compute(lookupActual, <String>[
        home,
        row['session'],
        row['turn'],
      ]);
      if (!mounted) return;
      if (answer == null) {
        toast('尚无连续的下一轮输入，或记录不完整');
        return;
      }
      setState(() => linkAnswers[row['id']] = answer);
    } catch (_) {
      toast('无法取回原对话，请检查本机记录和读取权限');
    } finally {
      if (mounted) setState(() => lookingUp = null);
    }
  }

  Future<void> fromLink([String initial = '']) async {
    final dialogContext = context;
    if (!ready) {
      await connect();
      if (!ready) return;
    }
    if (!dialogContext.mounted) return;
    final r = await showDialog<Json>(
      context: dialogContext,
      builder: (_) => LinkDialog(
        home: home,
        initial: initial,
        grant: () => access('codex', ask: true),
        records: all,
        initialMode: codexMode,
      ),
    );
    if (r == null || !mounted) return;
    final localOnly = r.remove('onlyLocal') == true;
    try {
      store.change((doc) => saveAnalysis(doc, r));
      await refresh(force: true);
      if (mounted) {
        linkAnswers.remove(r['id']);
        page();
        selectId(r['id']);
        final saved = all.where((v) => v['id'] == r['id']).firstOrNull;
        if (!localOnly && saved != null) {
          await runForecast(saved, regenerate: true);
        }
      }
    } catch (_) {
      toast('保存分析失败，请检查本地记录权限');
    }
  }

  void selectId(String id) => setState(() {
    selected = id;
    tab = _Tab.context;
  });
  void page({Agent? source, bool manage = false}) => filterBy(() {
    hooks = manage;
    oldestFirst = false;
    agent = source;
    project = null;
    filter = _Filter.all;
    query = '';
    search.clear();
    searchFocus.unfocus();
  });
  void showRow(Json r) {
    page();
    selectId(r['id']);
  }

  Future<ModelChoice?> modelDialog({
    String? prompt,
    bool primary = false,
    bool nativeMode = false,
  }) => showDialog<ModelChoice>(
    context: context,
    builder: (_) => ModelDialog(
      settings: models,
      access: modelAccess,
      prompt: prompt,
      primary: primary,
      automatic: autoCodex,
      nativeMode: nativeMode,
      requester: widget.requester,
    ),
  );

  Future<void> configureModels() async {
    final choice = await modelDialog();
    if (choice == null || !mounted) return;
    try {
      final next = ModelSettings.load(models.encode())..choose(choice.config);
      if (widget.testHome == null) {
        await native.invokeMethod<void>('saveModels', next.encode());
      }
      if (!mounted) return;
      if (choice.key.isNotEmpty) {
        modelAccess.remember(choice.config, choice.key);
      }
      setState(() => models = next);
      toast('已保存 · ${choice.config.title}'); // Secret remains in memory.
    } catch (_) {
      toast('模型配置保存失败');
    }
  }

  Future<void> askCloud(Json row) => runForecast(row, comparison: true);

  @override
  Widget build(BuildContext context) {
    final base = oldestFirst ? filtered.reversed.toList() : filtered;
    final list = base.where((r) => matches(r, filter)).toList();
    final active =
        list.where((r) => r['id'] == selected).firstOrNull ?? list.firstOrNull;
    final width = MediaQuery.sizeOf(context).width;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true): () {
          if (hooks) page();
          searchFocus.requestFocus();
        },
        const SingleActivator(LogicalKeyboardKey.keyL, meta: true): () =>
            fromLink(),
        const SingleActivator(LogicalKeyboardKey.keyR, meta: true): () =>
            refresh(force: true),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: Row(
            children: [
              sidebar(
                width < 1080
                    ? 178
                    : width < 1220
                    ? 202
                    : 222,
              ),
              VerticalDivider(width: 1, thickness: 1, color: edge),
              Expanded(
                child: Column(
                  children: [
                    topbar(),
                    rule(),
                    if (problem.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: tx(problem, color: danger),
                      ),
                    Expanded(
                      child: !ready
                          ? unlinked()
                          : hooks
                          ? managePanel()
                          : Row(
                              children: [
                                SizedBox(
                                  width: (width * .267).clamp(258.0, 356.0),
                                  child: recordList(base, list, active),
                                ),
                                VerticalDivider(
                                  width: 1,
                                  thickness: 1,
                                  color: edge,
                                ),
                                Expanded(
                                  child: active == null
                                      ? noRecords()
                                      : detail(active),
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
