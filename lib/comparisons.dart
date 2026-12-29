import 'core/registry.dart';
import 'model_config.dart';
import 'remote.dart' show requestMetadata;

// Retain 'cloud' and 'preference' as the active result for v1 history readers.
// Previous comparisons are snapshots and never form part of an LLM input.
const legacyTitle = 'DeepSeek 4.1 Flash';
String modelTitle(Json entry) => entry['model'] == null
    ? legacyTitle
    : '${entry["provider"]} · ${entry["model"]}';

Json? latestComparison(Json row) {
  if (row['cloud'] == null) return null;
  return <String, dynamic>{
    ...?row['cloudMeta'] as Json?,
    'text': row['cloud'],
    if (row['preference'] != null) 'preference': row['preference'],
  };
}

List<Json> priorComparisons(Json row) =>
    (row['previousModels'] as List? ?? const []).cast<Json>();

void saveComparison(Json row, ModelConfig api, String reply, int elapsedMs) {
  final old = latestComparison(row);
  if (old != null) {
    row['previousModels'] = [old, ...priorComparisons(row).take(4)];
  }
  row['cloud'] = reply;
  row['cloudMeta'] = <String, dynamic>{
    ...requestMetadata(api, row['inputHash']),
    'provider': api.provider.label,
    'model': api.model,
    'protocol': api.wire.label,
    'host': api.endpoint.authority,
    'time': DateTime.now().millisecondsSinceEpoch,
    'elapsedMs': elapsedMs,
  };
  row.remove('preference');
}
