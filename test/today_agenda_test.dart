import 'package:as_usual/domain.dart';
import 'package:as_usual/main.dart' show appTheme;
import 'package:as_usual/plan.dart';
import 'package:as_usual/store.dart';
import 'package:as_usual/today.dart';
import 'package:as_usual/ui_common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase/supabase.dart';

class _Store extends RecordStore {
  _Store(super.client);
  @override
  String get uid => 'user-1';
}

Future<_Store> _store(List<Record> records) async {
  final client = SupabaseClient('https://example.supabase.co', 'anon');
  client.auth.stopAutoRefresh();
  final store = _Store(client);
  store.members = [Member('m1', 'user-1', '我', '本人', memberColors.first, true)];
  store.currentId = 'm1';
  store.selfId = 'm1';
  store.loading = false;
  store.records = records;
  return store;
}

Record _exam(
  String id,
  String title,
  String date,
  String time, {
  bool done = false,
}) => Record(id, 'reminder', {
  'type': '检查',
  'title': title,
  'date': date,
  'time': time,
  'done': done,
}, 1, 'm1');

List<Record> _dec29({bool thyroidDone = false, bool ecgDone = false}) => [
  _exam('echo', '超声心动', '2026-12-29', '14:25'),
  _exam('thyroid', '甲状腺彩超', '2026-12-29', '15:30', done: thyroidDone),
  _exam('ecg', '心电图', '2026-12-29', '15:00', done: ecgDone),
];

Future<void> _pumpToday(WidgetTester tester, RecordStore store) async {
  tester.view.physicalSize = const Size(402, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: appTheme(),
      home: Scaffold(
        body: TodayTab(store: store, onReschedule: () async {}),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void _freeze(DateTime now) {
  appNow = () => now;
  addTearDown(() => appNow = DateTime.now);
}

void main() {
  test('undone exam is not past before its scheduled time', () {
    final echo = _exam('echo', '超声心动', '2026-12-29', '14:25');
    final eveningBefore = DateTime(2026, 12, 28, 23, 4);
    final morningOf = DateTime(2026, 12, 29, 10);
    expect(reminderTimePassed(echo, eveningBefore), isFalse);
    expect(reminderIsPastDay(echo, eveningBefore), isFalse);
    expect(isDone(echo), isFalse);
    expect(reminderTimePassed(echo, morningOf), isFalse);
    expect(reminderIsPastDay(echo, morningOf), isFalse);
    expect(reminderTimePassed(echo, DateTime(2026, 12, 29, 14, 25)), isTrue);
  });

  testWidgets(
    'evening before: undone Dec 29 exams stay in 近期安排 and unchecked',
    (tester) async {
      _freeze(DateTime(2026, 12, 28, 23, 4));
      await _pumpToday(tester, await _store(_dec29()));

      expect(find.text('近期安排'), findsOneWidget);
      expect(find.text('超声心动'), findsOneWidget);
      expect(find.text('甲状腺彩超'), findsOneWidget);
      expect(find.text('心电图'), findsOneWidget);
      expect(find.textContaining('明天'), findsNWidgets(3));
      expect(find.textContaining('过往和已完成'), findsNothing);
      final checks = tester.widgetList<CheckCircle>(find.byType(CheckCircle));
      expect(checks, isNotEmpty);
      expect(checks.every((c) => !c.checked), isTrue);
    },
  );

  testWidgets(
    'scheduled morning: undone Dec 29 exams stay on today and unchecked',
    (tester) async {
      _freeze(DateTime(2026, 12, 29, 10));
      await _pumpToday(tester, await _store(_dec29()));

      expect(find.text('超声心动'), findsOneWidget);
      expect(find.text('甲状腺彩超'), findsOneWidget);
      expect(find.text('心电图'), findsOneWidget);
      expect(find.text('近期安排'), findsNothing);
      expect(find.textContaining('过往和已完成'), findsNothing);
      expect(find.textContaining('今天'), findsWidgets);
      final checks = tester.widgetList<CheckCircle>(find.byType(CheckCircle));
      expect(checks.every((c) => !c.checked), isTrue);
    },
  );

  testWidgets(
    'scheduled afternoon: undone exam whose time passed stays on today',
    (tester) async {
      _freeze(DateTime(2026, 12, 29, 16));
      await _pumpToday(tester, await _store(_dec29()));

      expect(find.text('心电图'), findsOneWidget);
      expect(find.textContaining('过往和已完成'), findsNothing);
      final checks = tester.widgetList<CheckCircle>(find.byType(CheckCircle));
      expect(checks.every((c) => !c.checked), isTrue);
    },
  );

  testWidgets(
    'evening before: a user-completed future exam stays checked and is not past',
    (tester) async {
      _freeze(DateTime(2026, 12, 28, 23, 4));
      await _pumpToday(
        tester,
        await _store(_dec29(thyroidDone: true, ecgDone: true)),
      );

      expect(find.text('近期安排'), findsOneWidget);
      expect(find.text('超声心动'), findsOneWidget);
      expect(find.text('甲状腺彩超'), findsOneWidget);
      expect(find.text('心电图'), findsOneWidget);
      expect(find.textContaining('过往和已完成'), findsNothing);

      final echo = tester.widget<CheckCircle>(
        find.descendant(
          of: find.ancestor(
            of: find.text('超声心动'),
            matching: find.byType(ReminderRow),
          ),
          matching: find.byType(CheckCircle),
        ),
      );
      final thyroid = tester.widget<CheckCircle>(
        find.descendant(
          of: find.ancestor(
            of: find.text('甲状腺彩超'),
            matching: find.byType(ReminderRow),
          ),
          matching: find.byType(CheckCircle),
        ),
      );
      expect(echo.checked, isFalse);
      expect(thyroid.checked, isTrue);
    },
  );

  testWidgets('yesterday undone exam stays in 过往 and unchecked', (tester) async {
    _freeze(DateTime(2026, 12, 29, 10));
    await _pumpToday(
      tester,
      await _store([_exam('old', '入院常规心电图', '2026-12-28', '09:00')]),
    );
    expect(find.textContaining('过往和已完成'), findsOneWidget);
    await tester.tap(find.textContaining('过往和已完成'));
    await tester.pumpAndSettle();
    expect(find.text('入院常规心电图'), findsOneWidget);
    expect(find.textContaining('已过日期'), findsOneWidget);
    final check = tester.widget<CheckCircle>(find.byType(CheckCircle));
    expect(check.checked, isFalse);
  });
}
