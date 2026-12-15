import 'dart:io';
import 'dart:ui' as ui;

import 'package:as_usual/docs.dart';
import 'package:as_usual/domain.dart';
import 'package:as_usual/main.dart';
import 'package:as_usual/plan.dart';
import 'package:as_usual/store.dart';
import 'package:as_usual/today.dart';
import 'package:as_usual/ui_common.dart';
import 'package:as_usual/visit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase/supabase.dart';

Future<void> _loadFonts() async {
  Future<void> load(String family, String path) async {
    final file = File(path);
    if (!file.existsSync()) return;
    final bytes = file.readAsBytesSync();
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
  }

  await load('ShotLatin', '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf');
  await load(
    'ShotCJK',
    '/usr/share/fonts/truetype/droid/DroidSansFallbackFull.ttf',
  );
  await load(
    'Noto Sans SC',
    '/usr/share/fonts/truetype/droid/DroidSansFallbackFull.ttf',
  );
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  const iconCandidates = [
    '/home/ubuntu/sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ];
  for (final path in [
    if (flutterRoot != null)
      '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ...iconCandidates,
  ]) {
    if (!File(path).existsSync()) continue;
    await load('MaterialIcons', path);
    break;
  }
}

Future<void> _shoot(WidgetTester tester, String path, {double ratio = 2}) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('shot')),
  );
  final image = await tester.runAsync(
    () => boundary.toImage(pixelRatio: ratio),
  );
  final bytes = await tester.runAsync(
    () => image!.toByteData(format: ui.ImageByteFormat.png),
  );
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes!.buffer.asUint8List());
}

class _ShotStore extends RecordStore {
  _ShotStore(super.client);

  @override
  String get uid => 'user-1';

  @override
  Future<void> refreshStatus() async {}
}

Future<_ShotStore> _store(WidgetTester tester, List<Record> records) async {
  final client = SupabaseClient(
    'https://example.supabase.co',
    'public-anon-key',
  );
  client.auth.stopAutoRefresh();
  final store = _ShotStore(client);
  store.members = [
    Member('m1', 'user-1', '我', '本人', memberColors.first, true),
  ];
  store.currentId = 'm1';
  store.selfId = 'm1';
  store.loading = false;
  store.records = records;
  await tester.pump(Duration.zero);
  client.auth.stopAutoRefresh();
  return store;
}

Widget _frame(Widget body, {int tab = 0, bool nav = true}) {
  final theme = appTheme();
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: const Locale('zh', 'CN'),
    theme: theme.copyWith(
      textTheme: theme.textTheme.apply(
        fontFamily: 'ShotCJK',
        fontFamilyFallback: const ['ShotLatin'],
      ),
    ),
    home: RepaintBoundary(
      key: const Key('shot'),
      child: Scaffold(
        backgroundColor: pageBg,
        body: nav
            ? Column(
                children: [
                  Expanded(child: body),
                  HomeNavBar(tab: tab, onSelect: (_) {}),
                ],
              )
            : body,
        floatingActionButton: nav
            ? FloatingActionButton(
                onPressed: () {},
                tooltip: '添加',
                child: const Icon(Icons.add),
              )
            : null,
        floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      ),
    ),
  );
}

void main() {
  setUpAll(_loadFonts);

  testWidgets('paper screens at phone size', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_frame(const Login(), nav: false));
    await tester.pump();
    expect(find.text('如常'), findsOneWidget);
    await _shoot(tester, '/opt/cursor/artifacts/paper-login.png');

    final now = DateTime.now();
    final soon = day(now.add(const Duration(days: 3)));
    final later = day(now.add(const Duration(days: 10)));
    final past = day(now.subtract(const Duration(days: 12)));
    final store = await _store(tester, [
      Record('visit-next', 'reminder', {
        'type': '复查',
        'title': '复查',
        'date': soon,
        'time': '09:30',
        'place': '门诊',
      }, 1, 'm1'),
      Record('course-1', 'reminder', {
        'type': '康复',
        'title': '康复',
        'course': '康复',
        'date': past,
        'time': '10:00',
        'done': true,
      }, 1, 'm1'),
      Record('course-2', 'reminder', {
        'type': '康复',
        'title': '康复',
        'course': '康复',
        'date': soon,
        'time': '10:00',
      }, 1, 'm1'),
      Record('course-3', 'reminder', {
        'type': '康复',
        'title': '康复',
        'course': '康复',
        'date': later,
        'time': '10:00',
      }, 1, 'm1'),
      Record('lab', 'doc', {
        'category': '血常规',
        'title': '血常规',
        'hospital': '华西医院',
        'date': '2026-11-02',
      }, 1, 'm1'),
      Record('ct', 'doc', {
        'category': '影像',
        'title': '胸部CT',
        'hospital': '华西医院',
        'date': '2026-12-08',
        'in_pack': true,
      }, 1, 'm1'),
      Record('note', 'visit', {
        'title': '门诊',
        'date': past,
      }, 1, 'm1'),
    ]);
    store.activity = [
      Activity({
        'id': 3,
        'member_id': 'm1',
        'actor': 'family-2',
        'kind': 'doc',
        'title': '血常规',
        'created_at': '2026-12-14T08:00:00Z',
      }),
    ];

    await tester.pumpWidget(
      _frame(TodayTab(store: store, onReschedule: () async {}), tab: 0),
    );
    await tester.pump();
    expect(find.textContaining('好'), findsWidgets);
    await _shoot(tester, '/opt/cursor/artifacts/paper-today.png');

    await tester.pumpWidget(_frame(DocsTab(store: store), tab: 1));
    await tester.pump();
    expect(find.text('报告'), findsWidgets);
    expect(find.text('报告夹'), findsOneWidget);
    await _shoot(tester, '/opt/cursor/artifacts/paper-reports.png');

    await tester.pumpWidget(_frame(VisitTab(store: store), tab: 2));
    await tester.pump();
    expect(find.text('就诊'), findsWidgets);
    expect(find.text('带给医生的报告'), findsOneWidget);
    await _shoot(tester, '/opt/cursor/artifacts/paper-visit.png');

    await tester.pumpWidget(_frame(PlanTab(store: store), tab: 3));
    await tester.pump();
    expect(find.text('日程'), findsWidgets);
    await _shoot(tester, '/opt/cursor/artifacts/paper-schedule.png');

    await tester.binding.setSurfaceSize(const Size(360, 180));
    await tester.pumpWidget(
      const MaterialApp(
        debugShowCheckedModeBanner: false,
        home: RepaintBoundary(
          key: Key('shot'),
          child: _PaperZoom(),
        ),
      ),
    );
    await tester.pump();
    await _shoot(
      tester,
      '/opt/cursor/artifacts/paper-texture-tear-zoom.png',
      ratio: 4,
    );
  });
}

class _PaperZoom extends StatelessWidget {
  const _PaperZoom();

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: pageBg),
        const CustomPaint(painter: PaperFiberPainter()),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const ColoredBox(color: danJian, child: SizedBox(height: 72)),
            const TornEdge(overlap: 6),
            const Expanded(child: SizedBox.shrink()),
          ],
        ),
      ],
    );
  }
}
