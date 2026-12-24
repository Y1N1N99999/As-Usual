import 'dart:io';
import 'dart:ui' as ui;

import 'package:as_usual/docs.dart';
import 'package:as_usual/domain.dart';
import 'package:as_usual/main.dart';
import 'package:as_usual/plan.dart';
import 'package:as_usual/store.dart';
import 'package:as_usual/today.dart';
import 'package:as_usual/v6.dart';
import 'package:as_usual/visit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase/supabase.dart';

class _ShotStore extends RecordStore {
  _ShotStore(super.client);
  @override
  String get uid => 'user-1';
  @override
  Future<void> refreshStatus() async {}
}

Future<void> _fonts() async {
  Future<void> load(String family, String path) async {
    final file = File(path);
    if (!file.existsSync()) return;
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
    await loader.load();
  }

  await load(v6Sans, 'assets/fonts/NotoSansSC-Regular.ttf');
  await load(v6Kai, 'assets/fonts/LXGWWenKai-Regular.ttf');
  await load(
    'MaterialIcons',
    '${Platform.environment['FLUTTER_ROOT'] ?? '/home/ubuntu/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
}

Future<_ShotStore> _store(List<Record> records) async {
  final client = SupabaseClient('https://example.supabase.co', 'anon');
  client.auth.stopAutoRefresh();
  final store = _ShotStore(client);
  store.members = [Member('m1', 'user-1', '我', '本人', memberColors.first, true)];
  store.currentId = 'm1';
  store.selfId = 'm1';
  store.loading = false;
  store.records = records;
  return store;
}

Future<void> _shoot(WidgetTester tester, String name) async {
  await tester.pump();
  await tester.runAsync(() async {
    final context = tester.element(find.byType(MaterialApp));
    await precacheImage(const AssetImage('assets/paper/paper_v6.png'), context);
  });
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('shot')),
  );
  final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 2));
  final bytes = await tester.runAsync(
    () => image!.toByteData(format: ui.ImageByteFormat.png),
  );
  final file = File('/opt/cursor/artifacts/$name.png');
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes!.buffer.asUint8List());
}

Widget _app(Widget home, {int tab = 0}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      fontFamily: v6Sans,
      scaffoldBackgroundColor: v6Paper,
    ),
    home: RepaintBoundary(
      key: const Key('shot'),
      child: Scaffold(
        backgroundColor: v6Paper,
        body: home,
        bottomNavigationBar: HomeNavBar(tab: tab, onSelect: (_) {}, onAdd: () {}),
      ),
    ),
  );
}

String _day(int offset) =>
    day(DateTime.now().add(Duration(days: offset)));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_fonts);

  testWidgets('v6 today before follow-up', (tester) async {
    await tester.binding.setSurfaceSize(const Size(402, 874));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = await _store([
      Record('r1', 'reminder', {
        'date': _day(2),
        'time': '10:30',
        'title': '门诊复查',
        'type': '复查',
        'place': '社区医院',
        'note': '带上之前的血常规报告',
      }, 1, 'm1'),
      Record('n1', 'note', {
        'date': _day(0),
        'text': '晚饭后去河边走了一圈。',
      }, 1, 'm1'),
    ]);
    await tester.pumpWidget(
      _app(TodayTab(store: store, onReschedule: () async {})),
    );
    expect(find.textContaining('复查'), findsWidgets);
    await _shoot(tester, 'today_before_followup');
  });

  testWidgets('v6 today with day items', (tester) async {
    await tester.binding.setSurfaceSize(const Size(402, 874));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = await _store([
      for (final item in [
        ('08:20', '取检查单'),
        ('09:10', '抽血检查'),
        ('10:30', '门诊复查'),
        ('14:00', '取影像资料'),
        ('15:30', '预约下次复查'),
      ])
        Record(item.$1, 'reminder', {
          'date': _day(0),
          'time': item.$1,
          'title': item.$2,
          'note': '带证件',
        }, 1, 'm1'),
    ]);
    await tester.pumpWidget(
      _app(TodayTab(store: store, onReschedule: () async {})),
    );
    expect(find.text('还有 2 项'), findsOneWidget);
    await _shoot(tester, 'today_day_items');
  });

  testWidgets('v6 today idle with half flower', (tester) async {
    await tester.binding.setSurfaceSize(const Size(402, 874));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = await _store([
      Record('n1', 'note', {
        'date': _day(0),
        'text': '晚饭后去河边走了一圈。',
      }, 1, 'm1'),
    ]);
    await tester.pumpWidget(
      _app(TodayTab(store: store, onReschedule: () async {})),
    );
    expect(find.text('今天没有安排'), findsOneWidget);
    await _shoot(tester, 'today_idle_flower');
  });

  Future<_ShotStore> sample() => _store([
    Record('d1', 'doc', {
      'date': '2026-05-13',
      'category': '血常规',
      'title': '血常规',
      'hospital': '社区医院',
      'items': [
        {
          'name': '白细胞',
          'value': '3.2',
          'unit': '10^9/L',
          'reference': '3.5-9.5',
        },
      ],
    }, 1, 'm1'),
    Record('d0', 'doc', {
      'date': '2026-04-08',
      'category': '血常规',
      'title': '血常规',
      'items': [
        {
          'name': '白细胞',
          'value': '6.2',
          'unit': '10^9/L',
          'reference': '3.5-9.5',
        },
      ],
    }, 1, 'm1'),
  ]);

  testWidgets('v6 reports', (tester) async {
    await tester.binding.setSurfaceSize(const Size(402, 874));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(DocsTab(store: await sample()), tab: 1));
    await _shoot(tester, 'reports_v6');
  });

  testWidgets('v6 compare', (tester) async {
    await tester.binding.setSurfaceSize(const Size(402, 874));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: v6Sans, scaffoldBackgroundColor: v6Paper),
        home: RepaintBoundary(
          key: const Key('shot'),
          child: ComparePage(store: await sample()),
        ),
      ),
    );
    await _shoot(tester, 'compare_v6');
  });

  testWidgets('v6 visit', (tester) async {
    await tester.binding.setSurfaceSize(const Size(402, 874));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(VisitTab(store: await sample()), tab: 2));
    await _shoot(tester, 'visit_v6');
  });

  testWidgets('v6 plan', (tester) async {
    await tester.binding.setSurfaceSize(const Size(402, 874));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(PlanTab(store: await sample()), tab: 3));
    await _shoot(tester, 'plan_v6');
  });
}
