import 'dart:io';
import 'dart:ui' as ui;

import 'package:as_usual/docs.dart';
import 'package:as_usual/domain.dart';
import 'package:as_usual/pro.dart';
import 'package:as_usual/schedule_form.dart';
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

  const cjkCandidates = [
    '/usr/share/fonts/truetype/wqy/wqy-microhei.ttc',
    '/usr/share/fonts/truetype/droid/DroidSansFallbackFull.ttf',
  ];
  final cjk = cjkCandidates.cast<String?>().firstWhere(
    (path) => File(path!).existsSync(),
    orElse: () => null,
  );
  await load('ShotLatin', '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf');
  if (cjk != null) {
    await load('ShotCJK', cjk);
    await load('Noto Sans SC', cjk);
    await load('PingFang SC', cjk);
  }
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  const iconCandidates = [
    '/tmp/flutter-sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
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

Future<void> _shoot(WidgetTester tester, String path) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('shot')),
  );
  final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 2));
  final bytes = await tester.runAsync(
    () => image!.toByteData(format: ui.ImageByteFormat.png),
  );
  final png = bytes!.buffer.asUint8List();
  final targets = [
    path,
    '${Directory.systemTemp.path}/${path.split('/').last}',
  ];
  for (final target in targets) {
    try {
      final file = File(target);
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(png);
      return;
    } catch (_) {}
  }
  fail('screenshot $path');
}

class _ShotStore extends RecordStore {
  _ShotStore(super.client);

  @override
  String get uid => 'user-1';

  @override
  Future<void> refreshStatus() async {}
}

class _MemoryStore extends _ShotStore {
  _MemoryStore(super.client);

  var saves = 0;
  var deletes = 0;

  @override
  Future<String> save(
    String kind,
    Map<String, dynamic> data, {
    Record? old,
    String? memberId,
    String? id,
  }) async {
    saves++;
    final recordId = id ?? old?.id ?? 'saved-$saves';
    if (old == null) {
      records = [
        ...records,
        Record(
          recordId,
          kind,
          Map<String, dynamic>.from(data),
          1,
          memberId ?? current.id,
        ),
      ];
    } else {
      records = [
        for (final item in records)
          if (item.id == old.id)
            Record(
              old.id,
              old.kind,
              Map<String, dynamic>.from(data),
              old.revision + 1,
              old.memberId,
            )
          else
            item,
      ];
    }
    notifyListeners();
    return recordId;
  }

  @override
  Future<void> delete(Record r) async {
    deletes++;
    records = records.where((item) => item.id != r.id).toList();
    notifyListeners();
  }
}

Future<_MemoryStore> _memoryStore(WidgetTester tester) async {
  final client = SupabaseClient(
    'https://example.supabase.co',
    'public-anon-key',
  );
  client.auth.stopAutoRefresh();
  final store = _MemoryStore(client);
  store.members = [Member('m1', 'user-1', '我', '本人', memberColors.first, true)];
  store.currentId = 'm1';
  store.selfId = 'm1';
  store.loading = false;
  await tester.pump(Duration.zero);
  client.auth.stopAutoRefresh();
  return store;
}

Finder _sectionAdd(String title) {
  final row = find
      .ancestor(of: find.text(title), matching: find.byType(Row))
      .first;
  return find.descendant(of: row, matching: find.text('+ 添加'));
}

Future<_ShotStore> _store(WidgetTester tester, List<Record> records) async {
  final client = SupabaseClient(
    'https://example.supabase.co',
    'public-anon-key',
  );
  client.auth.stopAutoRefresh();
  final store = _ShotStore(client);
  store.members = [Member('m1', 'user-1', '我', '本人', memberColors.first, true)];
  store.currentId = 'm1';
  store.selfId = 'm1';
  store.loading = false;
  store.records = records;
  // 登录客户端会排一个 0 时长的刷新定时器。先把它走完，测试结束时才不会剩下。
  await tester.pump(Duration.zero);
  client.auth.stopAutoRefresh();
  return store;
}

Widget _app(Widget home, {String fontFamily = 'ShotLatin'}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: const Locale('zh', 'CN'),
    theme: ThemeData(
      useMaterial3: true,
      fontFamily: fontFamily,
      fontFamilyFallback: const ['ShotCJK', 'ShotLatin'],
      scaffoldBackgroundColor: pageBg,
      colorScheme: ColorScheme.fromSeed(
        seedColor: teal,
        primary: teal,
        surface: pageBg,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: line, width: 1.5),
        ),
      ),
    ),
    home: RepaintBoundary(
      key: const Key('shot'),
      child: Scaffold(backgroundColor: pageBg, body: home),
    ),
  );
}

void main() {
  setUpAll(_loadFonts);

  testWidgets('rainbow card uses an ordinary line', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 1180));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = await _store(tester, const []);
    await tester.pumpWidget(
      _app(TodayTab(store: store, onReschedule: () async {})),
    );
    await tester.pump();
    final line = quotes[quoteIndex(DateTime.now(), 0)];
    expect(find.text(line), findsOneWidget);
    expect(find.textContaining('吃不下'), findsNothing);
    expect(find.textContaining('告诉医生'), findsNothing);
    await tester.ensureVisible(find.text(line));
    await tester.pump();
    await _shoot(tester, '/opt/cursor/artifacts/rainbow-card.png');
  });

  testWidgets('medication schedule shows dose and tablet count', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 980));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(ScheduleEditorBody(onSave: (_) async {})));
    await tester.pump();
    await tester.tap(find.text('用药'));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('schedule_med_0_0')), '氨氯地平');
    await tester.enterText(find.byKey(const Key('schedule_dose_0_0')), '5mg');
    await tester.enterText(find.byKey(const Key('schedule_count_0_0')), '1');
    await tester.pump();
    expect(find.text('每片'), findsOneWidget);
    expect(find.text('片'), findsWidgets);
    await _shoot(tester, '/opt/cursor/artifacts/medication-dose.png');
  });

  testWidgets('report folder finds a report from a short keyword', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = await _store(tester, [
      Record(
        'ct',
        'doc',
        {
          'category': '影像',
          'title': '胸部CT',
          'hospital': '华西医院',
          'date': '2026-12-08',
          'modality': 'CT',
          'site': '胸部',
          'findings': '右肺上叶见磨玻璃结节',
        },
        1,
        'm1',
      ),
      Record(
        'lab',
        'doc',
        {
          'category': '血常规',
          'title': '血常规',
          'hospital': '华西医院',
          'date': '2026-11-02',
        },
        1,
        'm1',
      ),
    ]);
    await tester.pumpWidget(_app(DocsTab(store: store)));
    await tester.pump();
    expect(find.text('报告夹'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'CT');
    await tester.pump();
    expect(find.text('胸部CT'), findsOneWidget);
    expect(find.text('血常规'), findsNothing);
    expect(find.textContaining('磨玻璃'), findsNothing);
    await _shoot(tester, '/opt/cursor/artifacts/report-folder-search.png');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('visit page keeps a medication after its start date', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = await _store(tester, [
      Record(
        'sched',
        'reminder',
        {
          'type': '用药',
          'title': '氨氯地平',
          'date': day(DateTime.now().subtract(const Duration(days: 3))),
          'time': '08:00',
          'slots': [
            {
              'time': '08:00',
              'meds': [
                {'name': '氨氯地平', 'dose': '5mg', 'count': 1},
              ],
            },
            {
              'time': '20:00',
              'meds': [
                {'name': '氨氯地平', 'dose': '5mg', 'count': 1},
              ],
            },
          ],
        },
        1,
        'm1',
      ),
      Record('hand', 'med', {'text': '维生素C'}, 1, 'm1'),
    ]);
    await tester.pumpWidget(_app(VisitTab(store: store)));
    await tester.pump();
    expect(find.text('现在吃的药'), findsOneWidget);
    expect(find.text('氨氯地平，每片 5mg，每天 2 片'), findsOneWidget);
    expect(find.text('维生素C'), findsOneWidget);
    await tester.ensureVisible(find.text('现在吃的药'));
    await tester.pump();
    await _shoot(tester, '/opt/cursor/artifacts/visit-current-meds.png');
  });

  testWidgets('family plan has one redeem entry and no insurer copy', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = await _store(tester, const []);
    await tester.pumpWidget(_app(FamilyPlanPage(store: store)));
    await tester.pump();
    expect(find.text('保险公司的客户'), findsNothing);
    expect(find.textContaining('如果你的保险公司'), findsNothing);
    expect(find.text('我有兑换码'), findsNothing);
    expect(find.textContaining('家人或朋友生病了'), findsNothing);
    expect(find.textContaining('生病'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('送一份礼品卡（¥98 一年）'),
      300,
    );
    expect(find.text('送给家人一份'), findsOneWidget);
    expect(find.text('送一份礼品卡（¥98 一年）'), findsOneWidget);
    await tester.ensureVisible(find.text('送给家人一份'));
    await tester.pump();
    await _shoot(tester, '/opt/cursor/artifacts/family-plan-gift.png');
    await tester.scrollUntilVisible(find.text('兑换码'), 200);
    expect(find.text('兑换码'), findsOneWidget);
    await tester.ensureVisible(find.text('兑换码'));
    await tester.pump();
    await _shoot(tester, '/opt/cursor/artifacts/family-plan-redeem.png');
    await tester.tap(find.text('兑换码'));
    await tester.pumpAndSettle();
    expect(find.text('输入兑换码'), findsOneWidget);
    expect(find.text('兑换'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('gift card preview uses a warm line for the recipient', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _app(
        GiftCardSheet(
          wechatEnabled: false,
          onPay: (to, message, provider) async {},
        ),
        fontFamily: 'ShotCJK',
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField).at(0), '沐宝');
    await tester.enterText(find.byType(TextField).at(1), '如鱼得水');
    await tester.pump();
    expect(
      tester.widget<EditableText>(find.byType(EditableText).at(0)).controller.text,
      '沐宝',
    );
    expect(find.text('这份心意送给你'), findsOneWidget);
    expect(find.text('沐宝，这份心意送给你'), findsNothing);
    expect(find.text('如鱼得水'), findsWidgets);
    expect(find.text('如常家庭版，一年'), findsOneWidget);
    expect(find.text('送给谁'), findsOneWidget);
    expect(find.text('送给沐宝'), findsNothing);
    expect(find.textContaining('敬赠'), findsNothing);
    expect(find.textContaining('谨以此'), findsNothing);
    await _shoot(tester, '/opt/cursor/artifacts/gift-card-preview.png');
  });

  testWidgets('visit inputs collapse after save and taps keep the item', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = await _memoryStore(tester);
    await tester.pumpWidget(_app(VisitTab(store: store), fontFamily: 'ShotCJK'));
    await tester.pump();

    expect(find.text('例如：降压药，每天早上一次'), findsNothing);
    expect(find.text('想到什么写什么'), findsNothing);

    await tester.ensureVisible(_sectionAdd('现在吃的药'));
    await tester.tap(_sectionAdd('现在吃的药'));
    await tester.pump();
    expect(find.text('例如：降压药，每天早上一次'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '优甲乐半片每天');
    await tester.tap(find.text('记下'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('优甲乐半片每天'), findsOneWidget);
    expect(find.text('例如：降压药，每天早上一次'), findsNothing);
    expect(find.text('还没有记'), findsNothing);
    expect(store.deletes, 0);
    await tester.ensureVisible(find.text('优甲乐半片每天'));
    await tester.pump();
    await _shoot(tester, '/opt/cursor/artifacts/visit-med-saved.png');

    await tester.tap(find.text('优甲乐半片每天'));
    await tester.pump();
    expect(find.text('优甲乐半片每天'), findsOneWidget);
    expect(store.deletes, 0);
    await tester.tap(find.byIcon(Icons.check));
    await tester.pump();
    expect(find.text('优甲乐半片每天'), findsOneWidget);
    expect(find.text('还没有记'), findsNothing);
    expect(store.deletes, 0);
    await tester.ensureVisible(find.text('优甲乐半片每天'));
    await tester.pump();
    await _shoot(tester, '/opt/cursor/artifacts/visit-med-after-tap.png');

    await tester.tap(_sectionAdd('现在吃的药'));
    await tester.pump();
    expect(find.text('例如：降压药，每天早上一次'), findsOneWidget);

    await tester.ensureVisible(_sectionAdd('想问医生的问题'));
    await tester.tap(_sectionAdd('想问医生的问题'));
    await tester.pump();
    expect(find.text('想到什么写什么'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '这个药还要吃吗');
    await tester.tap(find.text('记下').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('这个药还要吃吗'), findsOneWidget);
    expect(find.text('想到什么写什么'), findsNothing);

    await tester.ensureVisible(find.text('这个药还要吃吗'));
    await tester.tap(find.text('这个药还要吃吗'));
    await tester.pump();
    expect(find.text('这个药还要吃吗'), findsOneWidget);
    expect(store.deletes, 0);

    final question = tester.getTopLeft(find.text('这个药还要吃吗'));
    await tester.tapAt(question + const Offset(-30, 10));
    await tester.pump();
    expect(find.text('这个药还要吃吗'), findsOneWidget);
    expect(store.deletes, 0);
    expect(store.byId('saved-2')?.data['done'], true);
  });
}
