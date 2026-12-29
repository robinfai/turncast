import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'core/registry.dart';
import 'core/mode.dart';
export 'package:lucide_icons_flutter/lucide_icons.dart';

const brand = Color(0xff404de0);
const v6 = SizedBox(height: 6),
    v12 = SizedBox(height: 12),
    v18 = SizedBox(height: 18),
    h6 = SizedBox(width: 6),
    h10 = SizedBox(width: 10),
    h14 = SizedBox(width: 14);

ThemeData appTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final surface = Color(dark ? 0xff191e26 : 0xffffffff);
  final scheme = ColorScheme.fromSeed(
    seedColor: brand,
    brightness: brightness,
    surface: surface,
    primary: dark ? const Color(0xffa6afff) : brand,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: dark ? const Color(0xff111318) : Colors.white,
    dividerColor: dark ? const Color(0xff303743) : const Color(0xffe4e7ec),
    splashFactory: NoSplash.splashFactory,
    tooltipTheme: const TooltipThemeData(
      waitDuration: Duration(milliseconds: 400),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    textSelectionTheme: TextSelectionThemeData(
      selectionColor: scheme.primary.withValues(alpha: .24),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surface,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
    ),
  );
}

mixin Components {
  BuildContext get context;
  bool get dark => Theme.of(context).brightness == Brightness.dark;
  Color tone(int light, int night) => Color(dark ? night : light);
  Color get ink => tone(0xff151b29, 0xfff0f3fa);
  Color get muted => tone(0xff586477, 0xffb3bfd1);
  Color get faint => tone(0xff727e91, 0xff96a4ba);
  Color get accent => tone(0xff3947d7, 0xffa1adff);
  Color get tint => tone(0xffedf0ff, 0xff262d50);
  Color get edge => tone(0xffe1e5eb, 0xff303745);
  Color get green => tone(0xff047c56, 0xff5cdeb0);
  Color get amber => tone(0xffad5613, 0xffffb576);
  Color get danger => tone(0xffc62e4e, 0xffff8aa1);
  Color get paper => tone(0xffffffff, 0xff1a1e27);
  Color get plain => tone(0xfff6f8fa, 0xff222834);
  Color get rail => tone(0xfff3f5f8, 0xff161920);
  Color get streamBg => tone(0xfff8f9fb, 0xff14171d);
  Color get blue => tone(0xff0085a5, 0xff66dbee);
  Color get primary => tone(0xff404de0, 0xff626ff4);
  Color agentColor(Agent a) =>
      a == Agent.codex ? green : tone(0xffbd4f1f, 0xffffa06b);

  TextStyle style(
    double size, {
    Color? color,
    int weight = 4,
    bool mono = false,
  }) => TextStyle(
    fontSize: size,
    color: color ?? ink,
    fontWeight: FontWeight.values[weight - 1],
    height: 1.46,
    fontFamily: mono ? 'Menlo' : null,
    letterSpacing: mono ? -.25 : 0,
  );
  Widget tx(
    String text, {
    double size = 13,
    Color? color,
    int weight = 4,
    int? lines,
    bool mono = false,
  }) => Text(
    text,
    style: style(size, color: color, weight: weight, mono: mono),
    maxLines: lines,
    overflow: lines == null ? null : TextOverflow.ellipsis,
  );
  BoxDecoration box({
    Color? bg,
    Color? border,
    double radius = 11,
    bool lift = false,
  }) => BoxDecoration(
    color: bg ?? paper,
    borderRadius: BorderRadius.circular(radius),
    border: border == null ? null : Border.all(color: border),
    boxShadow: lift
        ? [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.19 : .065),
              offset: const Offset(0, 3),
              blurRadius: 13,
            ),
            const BoxShadow(
              color: Color(0x09000000),
              offset: Offset(0, 1),
              blurRadius: 2,
            ),
          ]
        : null,
  );
  Widget rule() => Divider(height: 1, thickness: 1, color: edge);
  Widget modePicker(
    PredictionMode current,
    ValueChanged<PredictionMode> onChanged,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 14,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          tx('预测模式', size: 13, weight: 6),
          SegmentedButton<PredictionMode>(
            segments: [
              for (final mode in PredictionMode.values)
                ButtonSegment(value: mode, label: Text(mode.label)),
            ],
            style: SegmentedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              textStyle: style(12, weight: 6),
            ),
            selected: {current},
            onSelectionChanged: (v) {
              if (v.single != current) onChanged(v.single);
            },
          ),
        ],
      ),
      v6,
      tx(current.description, size: 12, color: muted),
    ],
  );

  Widget btn(
    String title,
    IconData icon,
    VoidCallback? action, {
    bool filled = false,
    bool destructive = false,
    bool compact = false,
  }) {
    final c = destructive
        ? danger
        : filled
        ? Colors.white
        : ink;
    return OutlinedButton.icon(
      onPressed: action,
      style: OutlinedButton.styleFrom(
        foregroundColor: c,
        backgroundColor: filled ? primary : paper,
        side: BorderSide(color: filled ? primary : edge),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 9 : 12,
          vertical: compact ? 6 : 8,
        ),
        textStyle: style(compact ? 12 : 12.5, weight: 6),
        minimumSize: Size(0, compact ? 28 : 33),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      icon: Icon(icon, size: compact ? 13 : 15),
      label: Text(title),
    );
  }

  Widget iconBtn(
    String tip,
    IconData icon,
    VoidCallback onTap, {
    Color? color,
    double size = 28,
  }) => IconButton(
    onPressed: onTap,
    tooltip: tip,
    icon: Icon(icon, size: 15),
    color: color ?? muted,
    constraints: BoxConstraints.tightFor(width: size, height: size),
    padding: EdgeInsets.zero,
    style: IconButton.styleFrom(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      minimumSize: Size.zero,
    ),
  );
  Widget link(
    String label,
    VoidCallback action, {
    Color? color,
    IconData? icon,
  }) => Tap(
    onTap: action,
    radius: 6,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, color: color ?? muted, size: 13),
            h6,
          ],
          tx(label, size: 12, weight: 6, color: color ?? muted),
        ],
      ),
    ),
  );
  Widget badge(
    String s, {
    Color? color,
    Color? bg,
    IconData? icon,
    bool rounded = false,
  }) {
    final c = color ?? accent;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 7),
      decoration: box(
        bg: bg ?? c.withValues(alpha: dark ? 0.12 : .067),
        border: c.withValues(alpha: .18),
        radius: rounded ? 18 : 6,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, color: c, size: 12),
            const SizedBox(width: 4),
          ],
          Flexible(child: tx(s, lines: 1, size: 11, weight: 6, color: c)),
        ],
      ),
    );
  }

  Widget agentBadge(Agent a) => badge(
    a.label,
    color: agentColor(a),
    icon: a == Agent.codex ? LucideIcons.terminal : LucideIcons.asterisk,
  );
  Widget dot(Color c) => Container(
    height: 7,
    width: 7,
    decoration: BoxDecoration(shape: BoxShape.circle, color: c),
  );
}

class Mark extends StatelessWidget {
  const Mark({super.key, this.size = 34});
  final double size;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .23),
    child: Image.asset(
      'assets/cursor.png',
      width: size,
      height: size,
      cacheWidth: (size * 3).round(),
      filterQuality: FilterQuality.high,
      excludeFromSemantics: true,
    ),
  );
}

String shortId(String s) =>
    s.length < 16 ? s : '${s.substring(0, 8)}…${s.substring(s.length - 4)}';
String stamp(int ms, {bool full = false}) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  String z(int v) => v.toString().padLeft(2, '0');
  final hm = '${z(t.hour)}:${z(t.minute)}';
  final md = '${z(t.month)}-${z(t.day)}';
  if (full) return '${t.year}-$md $hm:${z(t.second)}';
  return DateUtils.isSameDay(t, DateTime.now()) ? hm : md;
}

String folder(String path) =>
    path.split('/').where((s) => s.isNotEmpty).lastOrNull ?? '未提供目录';

class Tap extends StatelessWidget {
  const Tap({
    super.key,
    this.onTap,
    required this.child,
    this.color = Colors.transparent,
    this.radius = 8,
  });
  final VoidCallback? onTap;
  final Widget child;
  final Color color;
  final double radius;
  @override
  Widget build(BuildContext context) => Material(
    color: color,
    borderRadius: BorderRadius.circular(radius),
    child: InkWell(
      onTap: onTap,
      hoverColor: const Color(0x145b69ad),
      borderRadius: BorderRadius.circular(radius),
      child: child,
    ),
  );
}
