import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:as_usual/compare.dart';
import 'package:as_usual/compare_cards.dart';
import 'package:as_usual/domain.dart';
import 'package:as_usual/ui_common.dart';

Record doc(String id, String date, Map<String, dynamic> data) =>
    Record(id, 'doc', {'date': date, ...data}, 1);

Future<void> _loadFamily(String family, List<String> paths) async {
  final loader = FontLoader(family);
  var any = false;
  for (final path in paths) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final bytes = file.readAsBytesSync();
    loader.addFont(Future.value(bytes.buffer.asByteData()));
    any = true;
  }
  if (any) await loader.load();
}

Future<void> _font() async {
  await _loadFamily('AppLatin', [
    '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
    '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf',
  ]);
  await _loadFamily('AppCjk', ['assets/fonts/NotoSansSC-Regular.ttf']);
}

Future<void> _shot(WidgetTester tester, String name) async {
  await tester.pumpAndSettle();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('shot')),
  );
  final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 2));
  if (image == null) return;
  final data = await tester.runAsync(
    () => image.toByteData(format: ui.ImageByteFormat.png),
  );
  if (data == null) return;
  final png = data.buffer.asUint8List();
  for (final dir in ['/tmp', 'build/test-shots']) {
    final folder = Directory(dir);
    if (!folder.existsSync()) {
      try {
        folder.createSync(recursive: true);
      } catch (_) {
        continue;
      }
    }
    try {
      File('$dir/$name.png').writeAsBytesSync(png);
    } catch (_) {}
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(_font);

  testWidgets('same-day lab columns open the correct individual original', (
    tester,
  ) async {
    final cards = labCompareCards(
      [
        for (final id in ['a', 'b'])
          doc(id, '2026-12-26', {
            'category': '血常规',
            'items': [
              {
                'name': '血红蛋白',
                'value': id == 'a' ? '108' : '109',
                'unit': 'g/L',
                'flag': '↓',
              },
            ],
          }),
      ],
      {'2026-12-26'},
      onlyAbnormal: true,
    );
    final opened = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: LabCompareTable(cards: cards, onOpenDoc: opened.add),
          ),
        ),
      ),
    );
    expect(find.text('108 ↓'), findsOneWidget);
    expect(find.text('109 ↓'), findsOneWidget);
    await tester.tap(find.textContaining('12月26日 · 1'));
    await tester.tap(find.textContaining('12月26日 · 2'));
    expect(opened, ['a', 'b']);
  });

  test('a flag outside the selected pair cannot add a normal item', () {
    final cards = labCompareCards(
      [
        for (final id in ['1', '2', '3'])
          doc(id, '2026-12-0$id', {
            'category': '血常规',
            'items': [
              {
                'name': '血红蛋白',
                'value': '129',
                'unit': 'g/L',
                if (id == '1') 'flag': '↓',
              },
            ],
          }),
      ],
      {'2026-12-01', '2026-12-02', '2026-12-03'},
      onlyAbnormal: true,
      anchorDocId: '3',
      previousDocId: '2',
    );
    expect(cards, isEmpty);
  });

  testWidgets('abnormal lab cards stack on a narrow phone', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cards = labCompareCards(
      [
        doc('a', '2026-06-01', {
          'category': '血常规',
          'items': [
            {
              'name': '血红蛋白',
              'value': '108',
              'unit': 'g/L',
              'low': '115',
              'high': '150',
            },
            {
              'name': '血小板',
              'value': '86',
              'unit': '10^9/L',
              'low': '125',
              'high': '350',
            },
          ],
        }),
        doc('b', '2026-12-01', {
          'category': '血常规',
          'items': [
            {
              'name': '血红蛋白',
              'value': '128',
              'unit': 'g/L',
              'low': '115',
              'high': '150',
            },
            {
              'name': '血小板',
              'value': '72',
              'unit': '10^9/L',
              'low': '125',
              'high': '350',
            },
          ],
        }),
      ],
      {'2026-06-01', '2026-12-01'},
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          fontFamily: 'AppLatin',
          fontFamilyFallback: const ['AppCjk'],
          scaffoldBackgroundColor: pageBg,
        ),
        home: Scaffold(
          body: RepaintBoundary(
            key: const ValueKey('shot'),
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                const Text(
                  '血检对比',
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                const Text('列出记下的数字、单位和参考范围。', style: TextStyle(color: muted)),
                const SizedBox(height: 12),
                LabCompareView(cards: cards),
                const Text(
                  compareDisclaimer,
                  style: TextStyle(color: muted, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('数值增加'), findsNothing);
    expect(find.text('数值减少'), findsNothing);
    expect(find.text('偏高'), findsNothing);
    expect(find.text('偏低'), findsNothing);
    expect(find.textContaining('108'), findsWidgets);
    expect(find.textContaining('128'), findsWidgets);
    expect(find.text('血红蛋白'), findsOneWidget);
    expect(find.textContaining('上次'), findsWidgets);
    expect(find.textContaining('这次'), findsWidgets);
    expect(find.text(compareDisclaimer), findsOneWidget);
    await _shot(tester, 'lab-compare');
  });

  testWidgets('imaging follow-up card shows size and wording changes', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final earlier = doc('old', '2026-06-01', {
      'category': '影像',
      'modality': 'CT',
      'site': '胸部',
      'lesion': '右肺上叶',
      'size1': '8',
      'size2': '6',
      'terms': ['磨玻璃结节'],
    });
    final current = doc('new', '2026-12-01', {
      'category': '影像',
      'modality': 'CT',
      'site': '胸部',
      'follow_up': '3个月后',
      'change_words': '较前缩小',
      'lesions': [
        {
          'location': '右肺上叶尖段',
          'size1': '6',
          'size2': '5',
          'terms': ['磨玻璃结节', '钙化'],
          'note': '较前缩小',
        },
      ],
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          fontFamily: 'AppLatin',
          fontFamilyFallback: const ['AppCjk'],
          scaffoldBackgroundColor: pageBg,
        ),
        home: Scaffold(
          body: RepaintBoundary(
            key: const ValueKey('shot'),
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                const Text(
                  '影像复查',
                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
                ),
                ImagingCardList(
                  cards: imagingCards(current, [earlier, current]),
                  onSchedule: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('长径变小'), findsNothing);
    expect(find.textContaining('新出现'), findsNothing);
    expect(find.textContaining('钙化'), findsWidgets);
    expect(find.textContaining('较前缩小'), findsWidgets);
    expect(find.text(compareDisclaimer), findsOneWidget);
    expect(find.text('按报告里的建议加复查日程'), findsOneWidget);
    await _shot(tester, 'imaging-compare');
  });
}
