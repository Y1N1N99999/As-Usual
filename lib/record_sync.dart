import 'domain.dart';

const recordPageSize = 80;

class RecordCursor {
  const RecordCursor(this.updatedAt, this.id);
  final DateTime updatedAt;
  final String id;
}

final _uuid = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

RecordCursor? cursorOf(Record record) {
  final at = record.updatedAt;
  if (at == null || !_uuid.hasMatch(record.id)) return null;
  return RecordCursor(at.toUtc(), record.id);
}

bool cursorIsAfter(RecordCursor next, RecordCursor previous) {
  final byTime = next.updatedAt.compareTo(previous.updatedAt);
  if (byTime != 0) return byTime > 0;
  return next.id.compareTo(previous.id) > 0;
}

RecordCursor? latestCursor(Iterable<Record> records) {
  RecordCursor? best;
  for (final record in records) {
    final cursor = cursorOf(record);
    if (cursor == null) continue;
    if (best == null || cursorIsAfter(cursor, best)) best = cursor;
  }
  return best;
}

/// 后来的修订覆盖同一条；没出现在 [incoming] 里的记录仍保留。
List<Record> mergeRecords(List<Record> current, List<Record> incoming) {
  final byId = <String, Record>{for (final record in current) record.id: record};
  for (final record in incoming) {
    final previous = byId[record.id];
    if (previous == null || record.revision >= previous.revision) {
      byId[record.id] = record;
    }
  }
  return byId.values.toList();
}

List<Record> dropRecordIds(List<Record> current, Iterable<String> ids) {
  final gone = ids.toSet();
  if (gone.isEmpty) return current;
  return [for (final record in current) if (!gone.contains(record.id)) record];
}

String recordKeysetFilter(DateTime updatedAt, String id) {
  if (!_uuid.hasMatch(id)) {
    throw ArgumentError('bad record id');
  }
  final ts = updatedAt.toUtc().toIso8601String();
  return 'updated_at.gt."$ts",and(updated_at.eq."$ts",id.gt.$id)';
}

String tombstoneKeysetFilter(DateTime deletedAt, String id) {
  if (!_uuid.hasMatch(id)) {
    throw ArgumentError('bad tombstone id');
  }
  final ts = deletedAt.toUtc().toIso8601String();
  return 'deleted_at.gt."$ts",and(deleted_at.eq."$ts",id.gt.$id)';
}
