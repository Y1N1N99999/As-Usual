import 'dart:io';
import 'dart:ui' as ui;

import 'package:as_usual/docs.dart';
import 'package:as_usual/domain.dart';
import 'package:as_usual/main.dart';
import 'package:as_usual/plan.dart';
import 'package:as_usual/store.dart';
import 'package:as_usual/today.dart';
import 'package:as_usual/rc_theme.dart';
import 'package:as_usual/v6.dart';
import 'package:as_usual/visit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:as_usual/ui_common.dart';
import 'package:flutter/cupertino.dart' show CupertinoDatePicker;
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
  await load(v6Serif, 'assets/fonts/RuchangSerif.otf');
  await load('MaShanZheng', 'assets/fonts/MaShanZheng.ttf');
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
    await precacheImage(
      const AssetImage('assets/paper/landscape.png'),
      context,
    );
    await precacheImage(const AssetImage('assets/paper/paper.png'), context);
    await precacheImage(const AssetImage('assets/paper/surface.png'), context);
  });
  await tester.pump();
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 80));
  });
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('shot')),
  );
  final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 2));
  final bytes = await tester.runAsync(
    () => image!.toByteData(format: ui.ImageByteFormat.png),
  );
  final file = File('build/test-shots/$name.png');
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
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: appTheme(),
    builder: (context, child) {
      final mq = MediaQuery.of(context);
      return MediaQuery(
        data: mq.copyWith(
          padding: safe,
          viewPadding: safe,
          textScaler: TextScaler.linear(textScale),
        ),
        child: RepaintBoundary(key: const Key('shot'), child: child!),
      );
    },
    home: RcPaper(
      surface: tab == 0 ? RcSurface.home : RcSurface.inner,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(bottom: false, child: home),
        bottomNavigationBar: HomeNavBar(tab: tab, onSelect: (_) {}, onAdd: () {}),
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
    expect(find.byType(ReminderRow), findsWidgets);
    await _shoot(tester, 'today_day_items');
  });

  testWidgets('idle home shows landscape and no private notes', (tester) async {
    await setPhone(tester, const Size(402, 874));
    final store = await _store([
      Record('n1', 'note', {'date': _day(0), 'text': '晚饭后去河边走了一圈。'}, 1, 'm1'),
    ]);
    await tester.pumpWidget(
      _app(TodayTab(store: store, onReschedule: () async {})),
    );
    expect(find.text('暂无安排'), findsOneWidget);
    await _shoot(tester, 'today_idle_flower');
  });

  Future<_ShotStore> sample() => _store([
    Record(
      'd1',
      'doc',
      {
        'date': _day(-2),
        'category': '血常规',
        'title': '血常规',
        'hospital': '社区医院',
        'items': [
          {
            'name': '白细胞',
            'value': '3.2',
            'flag': '↓',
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
        'date': _day(-22),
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

  testWidgets('calendar, add choices, editor and time wheels use paper', (
    tester,
  ) async {
    await setPhone(tester, const Size(402, 874));
    final store = await sample();
    await tester.pumpWidget(
      _app(TodayTab(store: store, onReschedule: () async {})),
    );
    final now = DateTime.now();
    await tester.tap(find.text('${now.year}年${now.month}月'));
    await tester.pumpAndSettle();
    expect(find.text('全年日历'), findsOneWidget);
    await _shoot(tester, 'year');
    await tester.tap(find.byTooltip('下一年'));
    await tester.pumpAndSettle();
    expect(find.text('${now.year + 1} 年'), findsOneWidget);
    await tester.tap(find.text('今天').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('加日程'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<BottomSheet>(find.byType(BottomSheet)).backgroundColor,
      pageBg,
    );
    await _shoot(tester, 'schedule');
    await tester.ensureVisible(find.byKey(const Key('schedule_time')));
    await tester.tap(find.byKey(const Key('schedule_time')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<CupertinoDatePicker>(find.byType(CupertinoDatePicker))
          .use24hFormat,
      isTrue,
    );
    await _shoot(tester, 'time');
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    final c = tester.element(find.byType(TodayTab));
    showSheet<void>(c, SheetFrame(title: '添加', children: addChoices(c, store)));
    await tester.pumpAndSettle();
    final top = ['加日程', '拍报告', '我想问医生']
        .map(
          (v) => tester
              .getTopLeft(
                find.descendant(
                  of: find.byType(SheetFrame),
                  matching: find.text(v),
                ),
              )
              .dy,
        )
        .toList();
    expect(top[0] < top[1] && top[1] < top[2], isTrue);
    await _shoot(tester, 'add');
  });
  testWidgets('time filter has two endpoints and resets to one month', (
    tester,
  ) async {
    await setPhone(tester, const Size(402, 874));
    await tester.pumpWidget(_app(DocsTab(store: await sample()), tab: 1));
    await tester.tap(find.text('近1年'));
    await tester.pump();
    await tester.tap(find.byTooltip('筛选时间'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoDatePicker), findsOneWidget);
    await tester.tap(find.text('重置'));
    await tester.pumpAndSettle();
    expect(
      find.text(day(recentRange(DateTime.now(), 1).start)),
      findsOneWidget,
    );
    await _shoot(tester, 'date-range');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(find.text('2 份报告'), findsOneWidget);
  });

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
      expect(find.byKey(const Key('seal-an')), findsOneWidget);
      final seal = tester.getRect(find.byKey(const Key('seal-an')));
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
      expect(find.text('写随记'), findsNothing);
      expect(find.text('血检对比'), findsNothing);
      final mast = tester.getRect(find.text('如常'));
      expect(mast.top, greaterThanOrEqualTo(safe.top + 8));
      expect(find.text('最近随记'), findsNothing);
      expect(find.text('加日程'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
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

    await _shoot(tester, 'today_idle_320x640_text17_note_clear');
  });
}
