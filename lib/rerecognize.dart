import 'domain.dart';

class RecognizeDiff {
  const RecognizeDiff({
    required this.pageNotes,
    required this.added,
    required this.changed,
    required this.missing,
  });
  final List<String> pageNotes;
  final List<Json> added;
  final List<(Json original, Json incoming)> changed;
  final List<Json> missing;
}

String _itemKey(Json m) =>
    '${m['name'] ?? ''}|${m['unit'] ?? ''}|${m['page'] ?? ''}';

List<String> recognizePageNotes(Json original, Json incoming, List<String> notes) {
  final pages = <int>{};
  for (final m in (original['items'] as List? ?? const [])) {
    if (m is Map && m['page'] is num) pages.add((m['page'] as num).toInt());
  }
  for (final m in (incoming['items'] as List? ?? const [])) {
    if (m is Map && m['page'] is num) pages.add((m['page'] as num).toInt());
  }
  final files = original['files'] as List? ?? incoming['files'] as List? ?? const [];
  final total = files.isEmpty ? pages.length : files.length;
  final failed = notes.where((n) => n.contains('失败') || n.contains('超时')).length;
  final ok = total == 0 ? 0 : (total - failed).clamp(0, total);
  return [
    if (total > 0) '已识别 $ok/$total 页，其余保留原记录',
    ...notes,
  ];
}

RecognizeDiff diffRecognized(Json original, Json incoming, {List<String> notes = const []}) {
  final oldItems = [
    for (final m in (original['items'] as List? ?? const []))
      if (m is Map) Map<String, dynamic>.from(m),
  ];
  final newItems = [
    for (final m in (incoming['items'] as List? ?? const []))
      if (m is Map) Map<String, dynamic>.from(m),
  ];
  final oldBy = {for (final m in oldItems) _itemKey(m): m};
  final newBy = {for (final m in newItems) _itemKey(m): m};
  final added = <Json>[];
  final changed = <(Json, Json)>[];
  for (final entry in newBy.entries) {
    final prev = oldBy[entry.key];
    if (prev == null) {
      added.add(entry.value);
      continue;
    }
    if ('${prev['value']}' != '${entry.value['value']}' ||
        '${prev['reference']}' != '${entry.value['reference']}' ||
        '${prev['low']}' != '${entry.value['low']}' ||
        '${prev['high']}' != '${entry.value['high']}') {
      changed.add((prev, entry.value));
    }
  }
  final missing = [
    for (final entry in oldBy.entries)
      if (!newBy.containsKey(entry.key)) entry.value,
  ];
  return RecognizeDiff(
    pageNotes: recognizePageNotes(original, incoming, notes),
    added: added,
    changed: changed,
    missing: missing,
  );
}

/// 只应用用户勾选的新增或改动。失败页、漏项、原件、入包标记保持原记录。
Json applyRecognizeSelection({
  required Json original,
  required Json incoming,
  required Set<String> selectedKeys,
}) {
  final kept = [
    for (final m in (original['items'] as List? ?? const []))
      if (m is Map) Map<String, dynamic>.from(m),
  ];
  final incomingItems = [
    for (final m in (incoming['items'] as List? ?? const []))
      if (m is Map) Map<String, dynamic>.from(m),
  ];
  final byKey = {for (final m in kept) _itemKey(m): m};
  for (final item in incomingItems) {
    final key = _itemKey(item);
    if (!selectedKeys.contains(key)) continue;
    byKey[key] = {
      ...?byKey[key],
      ...item,
      if (byKey[key]?['manual'] == true) ...{
        'value': byKey[key]!['value'],
        'low': byKey[key]!['low'],
        'high': byKey[key]!['high'],
        'reference': byKey[key]!['reference'],
      },
    };
  }
  return {
    ...original,
    'items': byKey.values.toList(),
    'files': original['files'],
    'source_hash': original['source_hash'],
    'in_pack': original['in_pack'],
    'reviewed': false,
    if ('${original['date'] ?? ''}'.trim().isNotEmpty) 'date': original['date'],
    if (original['date_status'] != null) 'date_status': original['date_status'],
  };
}

String recognizeItemKey(Json m) => _itemKey(m);
