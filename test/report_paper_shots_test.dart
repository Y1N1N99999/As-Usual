import 'dart:io';
import 'dart:ui' as ui;

import 'package:as_usual/docs.dart';
import 'package:as_usual/domain.dart';
import 'package:as_usual/main.dart';
import 'package:as_usual/store.dart';
import 'package:as_usual/v6.dart';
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
    '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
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

Future<void> _phone(WidgetTester tester) async {
  const size = Size(390, 844);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

Widget _page(Widget home) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: appTheme(),
    home: RepaintBoundary(key: const Key('shot'), child: home),
  );
}

Record _thyroid() => Record(
  'thy',
  'doc',
  {
    'date': '2026-12-08',
    'category': '甲状腺功能',
    'title': '甲状腺功能',
    'hospital': '四川大学华西医院',
    'files': [
      {'path': 'thy.jpg', 'mime': 'image/jpeg'},
    ],
    'items': [
      {
        'name': '*促甲状腺激素(TSH)',
        'value': '3.910',
        'unit': 'mIU/L',
        'reference': '0.270-4.200',
      },
      {
        'name': '*三碘甲状腺原氨酸(T3)',
        'value': '1.26',
        'unit': 'nmol/L',
        'reference': '1.30-3.10',
        'flag': '↓',
      },
      {
        'name': '*游离三碘甲状腺原氨酸(FT3)',
        'value': '4.47',
        'unit': 'pmol/L',
        'reference': '3.60-7.50',
      },
      {
        'name': '*甲状腺素(T4)',
        'value': '68.50',
        'unit': 'nmol/L',
        'reference': '62.00-164.00',
      },
      {
        'name': '*游离甲状腺素(FT4)',
        'value': '15.90',
        'unit': 'pmol/L',
        'reference': '12.00-22.00',
      },
      {
        'name': '甲状腺球蛋白(Tg)',
        'value': '10.50',
        'unit': 'μg/L',
        'reference': '3.50-77.00',
      },
      {
        'name': '抗甲状腺球蛋白抗体(TgAb)',
        'value': '16.40',
        'unit': 'IU/ml',
        'reference': '0-115',
      },
      {
        'name': '抗甲状腺过氧化物酶抗体(TPOAb)',
        'value': '9.72',
        'unit': 'IU/ml',
        'reference': '0-34',
      },
    ],
  },
  1,
  'm1',
);

Record _urine() => Record(
  'urine',
  'doc',
  {
    'date': '2026-12-08',
    'category': '尿常规',
    'title': '尿沉渣镜检,尿液分析（干化学仪器法）',
    'hospital': '四川大学华西医院',
    'files': [
      {'path': 'urine.jpg', 'mime': 'image/jpeg'},
    ],
    'items': [
      {'name': '颜色(COL)', 'value': '黄色', 'reference': '黄/淡黄'},
      {'name': '浊度(TUR)', 'value': '清晰', 'reference': '清晰'},
      {'name': '*比重(SG)', 'value': '1.026', 'reference': '1.003-1.030'},
      {'name': '*酸碱度(pH)', 'value': '5.5', 'reference': '4.5-8.0'},
      {'name': '*隐血(BLD)', 'value': '20(1+)', 'reference': '阴性', 'flag': '↑'},
      {'name': '*白细胞酯酶(LEU)', 'value': '阴性', 'reference': '阴性'},
      {'name': '*蛋白质(PRO)', 'value': '阴性', 'reference': '阴性'},
    ],
  },
  1,
  'm1',
);

void _expectNoJudgments() {
  for (final word in ['偏低', '偏高', '范围内', '异常项', '异常', '正常', '好转', '严重']) {
    expect(find.text(word), findsNothing);
    expect(find.textContaining(word), findsNothing);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_fonts);

  testWidgets('thyroid report detail sits on paper and keeps recorded facts', (
    tester,
  ) async {
    await _phone(tester);
    final store = await _store([_thyroid()]);
    await tester.pumpWidget(_page(DocPage(store: store, id: 'thy')));
    await tester.pump();
    expect(find.text('甲状腺功能'), findsWidgets);
    expect(find.textContaining('三碘甲状腺原氨酸'), findsWidgets);
    expect(find.textContaining('1.26'), findsWidgets);
    expect(find.textContaining('nmol/L'), findsWidgets);
    expect(find.textContaining('参考 1.30-3.10'), findsOneWidget);
    expect(find.text('血常规'), findsNothing);
    expect(find.text('null · null'), findsNothing);
    _expectNoJudgments();
    await _shoot(tester, 'report-detail-thyroid');
  });

  testWidgets('urine report detail sits on paper and keeps recorded facts', (
    tester,
  ) async {
    await _phone(tester);
    final store = await _store([_urine()]);
    await tester.pumpWidget(_page(DocPage(store: store, id: 'urine')));
    await tester.pump();
    expect(find.textContaining('尿沉渣镜检'), findsWidgets);
    expect(find.textContaining('隐血'), findsWidgets);
    expect(find.textContaining('20(1+)'), findsWidgets);
    expect(find.textContaining('参考 阴性'), findsWidgets);
    expect(find.text('血常规'), findsNothing);
    expect(find.text('null · null'), findsNothing);
    _expectNoJudgments();
    await _shoot(tester, 'report-detail-urine');
  });

  testWidgets('lab compare titles thyroid rows by the report type', (
    tester,
  ) async {
    await _phone(tester);
    final store = await _store([_thyroid()]);
    await tester.pumpWidget(_page(ComparePage(store: store)));
    await tester.pump();
    expect(find.text('血检对比'), findsOneWidget);
    expect(find.text('甲状腺功能'), findsOneWidget);
    expect(find.text('血常规'), findsNothing);
    expect(find.text('甘油三酯'), findsNothing);
    expect(find.textContaining('甲状腺球蛋白'), findsWidgets);
    expect(find.textContaining('1.26'), findsWidgets);
    expect(find.textContaining('nmol/L'), findsWidgets);
    expect(find.text('12月8日'), findsWidgets);
    _expectNoJudgments();
    await _shoot(tester, 'lab-compare-thyroid');
  });
}
