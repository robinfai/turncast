import 'registry.dart';

enum PredictionMode {
  enhanced('Enhanced', '最近 8 轮对话和最多 5 个跨会话样例'),
  native('Native', '仅当前会话，按原顺序保留可见角色与进度');

  const PredictionMode(this.label, this.description);
  final String label, description;
  static PredictionMode of(Json row) => switch (row['mode']) {
    null || 'enhanced' => enhanced,
    'native' => native,
    _ => throw const FormatException('未知预测模式'),
  };
}

bool isNative(Json row) => PredictionMode.of(row) == PredictionMode.native;
