import 'dart:async';
import 'dart:convert';
import 'package:as_usual/domain.dart';
import 'package:as_usual/docs.dart';
import 'package:as_usual/main.dart' show appTheme;
import 'package:as_usual/store.dart';
import 'package:as_usual/ui_common.dart';
import 'package:as_usual/compare.dart';
import 'package:as_usual/visit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Store extends RecordStore {
  _Store(super.client);
  @override
  String get uid => 'tester';
}

const member = 'a';
const rid = '55ad6486-7ad3-4c15-85aa-66dbfa9a323f';
_Store setup(Future<http.Response> Function(http.Request) handler) {
  final c = SupabaseClient(
    'https://example.invalid',
    'test',
    httpClient: MockClient((req) async {
      final response = await handler(req);
      return http.Response.bytes(
        response.bodyBytes,
        response.statusCode,
        headers: response.headers,
        request: req,
      );
    }),
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );
  final store = _Store(c)
    ..selfId = member
    ..currentId = member
    ..loading = false
    ..members = [Member(member, 'tester', '我', '本人', memberColors.first, true)];
  addTearDown(() {
    store.dispose();
    unawaited(c.dispose());
  });
  return store;
}

http.Response reply(Object body, [int code = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  code,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
Json row(Json data, {int rev = 1, String kind = 'question'}) => {
  'kind': kind,
  'id': rid,
  'member_id': member,
  'data': data,
  'revision': rev,
};
void main() {
  test(
    'one request per insert/update/delete, only publish after acknowledgement',
    () async {
      final calls = <http.Request>[];
      final response = Completer<http.Response>();
      final s = setup((req) async {
        calls.add(req);
        switch (req.method) {
          case 'POST':
            return response.future;
          case 'PATCH':
            return reply([
              row({'text': '更新'}, rev: 2),
            ]);
          case 'DELETE':
            return reply([
              {'id': rid},
            ]);
          default:
            throw StateError('Unexpected round trip');
        }
      });
      final saving = s.save('question', {'text': '问题'}, id: rid);
      await Future<void>.delayed(Duration.zero);
      expect(s.records, isEmpty);
      response.complete(reply(row({'text': '问题'}), 201));
      expect(await saving, rid);
      expect(calls, hasLength(1));
      expect(s.records.single.data['text'], '问题');
      await s.save('question', {'text': '更新'}, old: s.records.single);
      expect(s.records.single.revision, 2);
      expect(calls.last.url.queryParameters['revision'], 'eq.1');
      await s.delete(s.records.single);
      expect(calls.last.url.queryParameters['revision'], 'eq.2');
      expect(s.records, isEmpty);
      expect(calls.map((r) => r.method), ['POST', 'PATCH', 'DELETE']);
    },
  );
  test('failed revision never changes local data', () async {
    final s = setup((_) async => reply([]));
    final r = Record.fromJson(row({'text': '原问题'}));
    s.records = [r];
    await expectLater(
      s.save('question', {'text': '冲突'}, old: r),
      throwsStateError,
    );
    await expectLater(s.delete(r), throwsStateError);
    expect(s.records.single.data['text'], '原问题');
  });
  test(
    'stable id verification resolves a lost response without another insert',
    () async {
      final calls = <String>[];
      final s = setup((req) async {
        calls.add(req.method);
        if (req.method == 'POST') throw http.ClientException('response lost');
        return reply([
          row({'text': '已保存'}),
        ]);
      });
      await s.save('question', {'text': '已保存'}, id: rid);
      expect(s.records.single.id, rid);
      expect(calls, ['POST', 'GET']);
    },
  );
  test('unverifiable write keeps the original cleanup guard', () async {
    final s = setup((req) async => throw http.ClientException('offline'));
    await expectLater(
      s.save('doc', {}, id: rid),
      throwsA(isA<RecordSaveOutcomeUnknown>()),
    );
    expect(s.records, isEmpty);
  });
  test('repeated schedule returns all rows in one POST', () async {
    var calls = 0;
    final s = setup((req) async {
      calls++;
      final rows = jsonDecode(req.body) as List;
      return reply([
        for (final r in rows) {...r as Map, 'revision': 1},
      ], 201);
    });
    await s.insertMany('reminder', [
      {'date': '2026-12-26'},
      {'date': '2026-12-27'},
    ]);
    expect(s.of('reminder'), hasLength(2));
    expect(calls, 1);
  });
  test('month-end, group and next visit boundaries', () {
    expect(day(recentRange(DateTime(2024, 3, 31), 1).start), '2024-02-29');
    expect(day(recentRange(DateTime(2024, 2, 29), 12).start), '2023-02-28');
    expect(reportGroup({'category': '影像'}), '放射检查');
    expect(reportGroup({'category': '甲状腺功能'}), '检验');
    expect(reportGroup({'category': '病理'}), '其他检查');
    final r = Record(
      'v',
      'reminder',
      {
        'type': '就诊',
        'title': '心内科',
        'date': day(DateTime.now().add(const Duration(days: 2))),
        'time': '18:10',
      },
      1,
      member,
    );
    expect(nextVisit([r]), r);
    expect(isClinicVisit(r), true);
    expect(clockText('18:10'), '18:10');
  });
  test('only explicit abnormalities retain a row, with its prior values', () {
    final labs = [
      for (int i = 1; i < 3; i++)
        Record(
          'd$i',
          'doc',
          {
            'date': '2026-12-0$i',
            'category': '血常规',
            'items': [
              {
                'name': '白细胞',
                'value': '$i',
                'unit': 'G/L',
                'flag': i == 1 ? '' : '↓',
              },
              {'name': '血小板', 'value': '123', 'unit': 'G/L'},
              {'name': '血红蛋白', 'value': '122', 'unit': 'g/L', 'flag': '正常'},
            ],
          },
          1,
          member,
        ),
    ];
    final cards = labCompareCards(labs, {
      '2026-12-01',
      '2026-12-02',
    }, onlyAbnormal: true);
    expect(cards.single.name, contains('白细胞'));
    expect(cards.single.points, hasLength(2));
  });
  testWidgets(
    'named manual visit survives returning to history and can be cancelled',
    (tester) async {
      var writes = 0;
      final store = setup((req) async {
        writes++;
        final body = jsonDecode(utf8.decode(req.bodyBytes)) as Json;
        return reply({...body, 'revision': 1}, 201);
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          home: Scaffold(
            body: ListenableBuilder(
              listenable: store,
              builder: (_, _) => VisitTab(store: store),
            ),
          ),
        ),
      );
      await tester.ensureVisible(find.text('已就诊'));
      await tester.tap(find.text('已就诊'));
      await tester.pumpAndSettle();
      expect(find.text('命名此次就诊'), findsOneWidget);
      expect(
        Theme.of(
          tester.element(find.byType(AlertDialog)),
        ).dialogTheme.backgroundColor,
        pageBg,
      );
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(writes, 0);
      await tester.tap(find.text('已就诊'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '十二月复诊');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(writes, 1);
      await tester.ensureVisible(find.text('就诊记录查询'));
      await tester.tap(find.text('就诊记录查询'));
      await tester.pumpAndSettle();
      expect(find.text('十二月复诊'), findsOneWidget);
    },
  );
}
