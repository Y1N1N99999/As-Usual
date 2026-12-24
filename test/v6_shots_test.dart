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

Widget _app(
  Widget home, {
  int tab = 0,
  EdgeInsets safe = const EdgeInsets.only(top: 47, bottom: 34),
  double textScale = 1,
}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: appTheme(),
    builder: (context, child) {
      final mq = MediaQuery.of(context);
      return MediaQuery(
        data: mq.copyWith(
          padding: safe,
          viewPadding: safe,
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      );
    },
    home: RepaintBoundary(
      key: const Key('shot'),
      child: Scaffold(
        extendBody: true,
        backgroundColor: v6Paper,
        body: SafeArea(
          bottom: false,
          child: tab == 0
              ? home
              : Padding(
                  padding: EdgeInsets.only(bottom: 58 + safe.bottom),
                  child: home,
                ),
        ),
        bottomNavigationBar: HomeNavBar(
          tab: tab,
          onSelect: (_) {},
          onAdd: () {},
        ),
      ),
    ),
  );
}

String _day(int offset) => day(DateTime.now().add(Duration(days: offset)));

Future<void> setPhone(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

Future<void> pumpIdle(
  WidgetTester tester, {
  required Size size,
  EdgeInsets safe = const EdgeInsets.only(top: 47, bottom: 34),
  double textScale = 1,
}) async {
  await setPhone(tester, size);
  final store = await _store([
    Record('n1', 'note', {'date': _day(0), 'text': '晚饭后去河边走了一圈。'}, 1, 'm1'),
  ]);
  await tester.pumpWidget(
    _app(
      TodayTab(store: store, onReschedule: () async {}),
      safe: safe,
      textScale: textScale,
    ),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 20));
  await tester.pump();
}

Rect flowerPetals(WidgetTester tester, Size size) {
  final box = tester.getRect(find.byType(HalfFlowerBloom));
  final radius = v6FlowerRadius(size.width, box.height);
  if (radius <= 0) {
    return Rect.fromLTWH(0, size.height, size.width, 0);
  }
  return Rect.fromLTRB(0, box.bottom - radius, size.width, box.bottom);
}

Future<void> revealNote(WidgetTester tester) async {
  if (find.text('最近随记').evaluate().isEmpty) {
    await tester.drag(find.byType(ListView), const Offset(0, -320));
    await tester.pump();
  }
  final note = tester.getRect(find.text('最近随记'));
  final list = tester.getRect(find.byType(ListView));
  if (note.bottom > list.bottom - 1 || note.top < list.top + 1) {
    await tester.drag(find.byType(ListView), const Offset(0, -240));
    await tester.pump();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_fonts);

  testWidgets('v6 today before follow-up', (tester) async {
    await setPhone(tester, const Size(402, 874));
    final store = await _store([
      Record(
        'r1',
        'reminder',
        {
          'date': _day(2),
          'time': '10:30',
          'title': '门诊复查',
          'type': '复查',
          'place': '社区医院',
          'note': '带上之前的血常规报告',
        },
        1,
        'm1',
      ),
      Record('n1', 'note', {'date': _day(0), 'text': '晚饭后去河边走了一圈。'}, 1, 'm1'),
    ]);
    await tester.pumpWidget(
      _app(TodayTab(store: store, onReschedule: () async {})),
    );
    expect(find.textContaining('复查'), findsWidgets);
    await _shoot(tester, 'today_before_followup');
  });

  testWidgets('v6 today with day items', (tester) async {
    await setPhone(tester, const Size(402, 874));
    final store = await _store([
      for (final item in [
        ('08:20', '取检查单'),
        ('09:10', '抽血检查'),
        ('10:30', '门诊复查'),
        ('14:00', '取影像资料'),
        ('15:30', '预约下次复查'),
      ])
        Record(
          item.$1,
          'reminder',
          {'date': _day(0), 'time': item.$1, 'title': item.$2, 'note': '带证件'},
          1,
          'm1',
        ),
    ]);
    await tester.pumpWidget(
      _app(TodayTab(store: store, onReschedule: () async {})),
    );
    expect(find.text('还有 2 项'), findsOneWidget);
    await _shoot(tester, 'today_day_items');
  });

  testWidgets('v6 today idle with half flower', (tester) async {
    await setPhone(tester, const Size(402, 874));
    final store = await _store([
      Record('n1', 'note', {'date': _day(0), 'text': '晚饭后去河边走了一圈。'}, 1, 'm1'),
    ]);
    await tester.pumpWidget(
      _app(TodayTab(store: store, onReschedule: () async {})),
    );
    expect(find.text('今天没有安排'), findsOneWidget);
    await _shoot(tester, 'today_idle_flower');
  });

  Future<_ShotStore> sample() => _store([
    Record(
      'd1',
      'doc',
      {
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
      },
      1,
      'm1',
    ),
    Record(
      'd0',
      'doc',
      {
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
      },
      1,
      'm1',
    ),
  ]);

  testWidgets('v6 reports', (tester) async {
    await setPhone(tester, const Size(402, 874));
    await tester.pumpWidget(_app(DocsTab(store: await sample()), tab: 1));
    await _shoot(tester, 'reports_v6');
  });

  testWidgets('v6 compare', (tester) async {
    await setPhone(tester, const Size(402, 874));
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: appTheme(),
        home: RepaintBoundary(
          key: const Key('shot'),
          child: ComparePage(store: await sample()),
        ),
      ),
    );
    await _shoot(tester, 'compare_v6');
  });

  testWidgets('v6 visit', (tester) async {
    await setPhone(tester, const Size(402, 874));
    await tester.pumpWidget(_app(VisitTab(store: await sample()), tab: 2));
    await _shoot(tester, 'visit_v6');
  });

  testWidgets('v6 plan', (tester) async {
    await setPhone(tester, const Size(402, 874));
    await tester.pumpWidget(_app(PlanTab(store: await sample()), tab: 3));
    await _shoot(tester, 'plan_v6');
  });

  testWidgets('mast stays below the safe area on tall and short phones', (
    tester,
  ) async {
    for (final size in const [Size(402, 874), Size(390, 844), Size(320, 640)]) {
      final safe = size.height <= 640
          ? const EdgeInsets.only(top: 24)
          : const EdgeInsets.only(top: 47, bottom: 34);
      await pumpIdle(tester, size: size, safe: safe);
      expect(tester.takeException(), isNull);
      final mast = tester.getRect(find.text('如常'));
      expect(mast.top, greaterThanOrEqualTo(safe.top + 10));
      expect(find.text('安'), findsOneWidget);
      final seal = tester.getRect(find.text('安'));
      expect(seal.top, greaterThanOrEqualTo(safe.top + 10));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
  });

  testWidgets('today layout holds at 1.7 text on three phone sizes', (
    tester,
  ) async {
    for (final size in const [Size(402, 874), Size(390, 844), Size(320, 640)]) {
      final safe = size.height <= 640
          ? const EdgeInsets.only(top: 24)
          : const EdgeInsets.only(top: 47, bottom: 34);
      await pumpIdle(tester, size: size, safe: safe, textScale: 1.7);
      expect(tester.takeException(), isNull);
      expect(find.text('如常'), findsOneWidget);
      expect(find.text('写随记'), findsOneWidget);
      expect(find.text('血检对比'), findsOneWidget);
      final mast = tester.getRect(find.text('如常'));
      expect(mast.top, greaterThanOrEqualTo(safe.top + 8));
      final days = [
        for (final label in ['21', '22', '23', '24', '25', '26', '27'])
          tester.getRect(find.text(label)),
      ]..sort((a, b) => a.left.compareTo(b.left));
      for (var i = 0; i < days.length - 1; i++) {
        expect(days[i].right + 2, lessThanOrEqualTo(days[i + 1].left));
      }
      await revealNote(tester);
      expect(find.text('最近随记'), findsOneWidget);
      final note = tester.getRect(find.text('最近随记'));
      final list = tester.getRect(find.byType(ListView));
      expect(note.height, greaterThan(12));
      expect(note.top, greaterThanOrEqualTo(list.top - 0.5));
      expect(note.bottom, lessThanOrEqualTo(list.bottom + 0.5));
      final petals = flowerPetals(tester, size);
      expect(note.bottom + 4, lessThanOrEqualTo(petals.top + 0.5));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
  });

  testWidgets('320x640 keeps the recent note fully readable', (tester) async {
    for (final scale in [1.0, 1.7]) {
      const size = Size(320, 640);
      await pumpIdle(
        tester,
        size: size,
        safe: const EdgeInsets.only(top: 24),
        textScale: scale,
      );
      expect(tester.takeException(), isNull);
      if (scale == 1) {
        expect(find.text('最近随记'), findsOneWidget);
      } else {
        await revealNote(tester);
      }
      final note = tester.getRect(find.text('最近随记'));
      final noteText = tester.getRect(find.textContaining('晚饭后'));
      final list = tester.getRect(find.byType(ListView));
      expect(note.height, greaterThan(12));
      expect(noteText.height, greaterThan(12));
      expect(note.top, greaterThanOrEqualTo(list.top - 0.5));
      expect(note.bottom, lessThanOrEqualTo(list.bottom + 0.5));
      expect(noteText.top, greaterThanOrEqualTo(list.top - 0.5));
      expect(noteText.bottom, lessThanOrEqualTo(list.bottom + 0.5));
      final petals = flowerPetals(tester, size);
      expect(note.bottom + 4, lessThanOrEqualTo(petals.top + 0.5));
      expect(noteText.bottom + 4, lessThanOrEqualTo(petals.top + 0.5));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
  });

  testWidgets('idle flower sits just below the recent note on a tall phone', (
    tester,
  ) async {
    await pumpIdle(tester, size: const Size(402, 874));
    expect(tester.takeException(), isNull);
    final note = tester.getRect(find.text('最近随记'));
    final flower = tester.getRect(find.byType(HalfFlowerBloom));
    final petals = flowerPetals(tester, const Size(402, 874));
    expect(note.bottom + 4, lessThanOrEqualTo(petals.top + 0.5));
    expect(petals.top - note.bottom, lessThan(120));
    expect(flower.bottom, greaterThan(860));
    expect(petals.height, greaterThan(180));
  });

  testWidgets('proportion shots', (tester) async {
    await pumpIdle(tester, size: const Size(402, 874));
    await _shoot(tester, 'today_idle_402x874_proportions');
    await pumpIdle(tester, size: const Size(390, 844));
    await _shoot(tester, 'today_idle_390x844_proportions');
    await pumpIdle(
      tester,
      size: const Size(320, 640),
      safe: const EdgeInsets.only(top: 24),
    );
    await _shoot(tester, 'today_idle_320x640_note_clear');
    await pumpIdle(tester, size: const Size(402, 874), textScale: 1.7);
    await _shoot(tester, 'today_idle_402x874_text17_proportions');
    await pumpIdle(
      tester,
      size: const Size(320, 640),
      safe: const EdgeInsets.only(top: 24),
      textScale: 1.7,
    );
    await _shoot(tester, 'today_idle_320x640_text17_initial');
    await revealNote(tester);
    await _shoot(tester, 'today_idle_320x640_text17_note_clear');
  });
}
