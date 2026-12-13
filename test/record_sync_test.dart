import 'package:as_usual/domain.dart';
import 'package:as_usual/recognize_flow.dart';
import 'package:as_usual/record_sync.dart';
import 'package:flutter_test/flutter_test.dart';

Record sample(
  String id,
  int revision,
  String updatedAt, {
  String kind = 'note',
}) {
  return Record.fromJson({
    'id': id,
    'kind': kind,
    'data': {'date': '2026-12-13'},
    'revision': revision,
    'member_id': 'member-1',
    'updated_at': updatedAt,
  });
}

void main() {
  const first = '11111111-1111-4111-8111-111111111111';
  const second = '22222222-2222-4222-8222-222222222222';

  test('merge keeps records that were not on this page', () {
    final older = sample(first, 1, '2026-12-13T00:00:00Z');
    final kept = sample(second, 4, '2026-12-13T00:00:01Z', kind: 'visit');
    final newer = sample(first, 2, '2026-12-13T00:00:02Z');
    final stale = sample(first, 1, '2026-12-13T00:00:03Z');
    final merged = mergeRecords([older, kept], [stale, newer]);
    expect(merged.map((record) => record.id).toSet(), {first, second});
    expect(merged.firstWhere((record) => record.id == first).revision, 2);
    expect(merged.firstWhere((record) => record.id == second).kind, 'visit');
  });

  test('cursor moves only forward and the filter quotes the timestamp', () {
    final early = sample(first, 1, '2026-12-13T01:02:03.000Z');
    final later = sample(second, 1, '2026-12-13T01:02:03.000Z');
    final earlyCursor = cursorOf(early)!;
    final laterCursor = cursorOf(later)!;
    expect(cursorIsAfter(laterCursor, earlyCursor), isTrue);
    expect(cursorIsAfter(earlyCursor, laterCursor), isFalse);
    expect(latestCursor([early, later])!.id, second);
    final filter = recordKeysetFilter(earlyCursor.updatedAt, earlyCursor.id);
    expect(filter, contains('updated_at.gt."2026-12-13T01:02:03.000Z"'));
    expect(filter, contains('id.gt.$first'));
    expect(
      () => recordKeysetFilter(earlyCursor.updatedAt, 'not-an-id'),
      throwsArgumentError,
    );
  });

  test('dropping deleted ids leaves the other records', () {
    final records = [
      sample(first, 1, '2026-12-13T00:00:00Z'),
      sample(second, 1, '2026-12-13T00:00:01Z'),
    ];
    final left = dropRecordIds(records, [first]);
    expect(left, hasLength(1));
    expect(left.single.id, second);
  });

  test('multi-page and pdf recognition waits for background steps', () {
    expect(
      recognizeInBackground(['aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa/bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb/one.jpg']),
      isFalse,
    );
    expect(
      recognizeInBackground([
        'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa/bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb/one.jpg',
        'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa/bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb/two.jpg',
      ]),
      isTrue,
    );
    expect(
      recognizeInBackground(['aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa/bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb/report.PDF']),
      isTrue,
    );
  });

  test('background fields are not saved into the report draft', () {
    final result = takeDraft({
      'support': 'item_list',
      'items': <Map<String, dynamic>>[],
      'job_id': 'job',
      'status': 'done',
      'wait_ms': 1000,
      'done': 2,
      'total': 2,
      'failed_pages': <int>[],
      'quality': 'ok',
      'truncated': false,
      'page_count': 2,
    });
    expect(result.draft.containsKey('job_id'), isFalse);
    expect(result.draft.containsKey('status'), isFalse);
    expect(result.draft.containsKey('wait_ms'), isFalse);
    expect(result.draft['support'], 'item_list');
  });
}
