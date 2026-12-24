import 'dart:io';

import 'package:as_usual/docs.dart';
import 'package:as_usual/domain.dart';
import 'package:as_usual/paper.dart';
import 'package:as_usual/v6.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _loadChineseFont() async {
  final latin = File(
    '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
  ).readAsBytesSync();
  final latinLoader = FontLoader('ReportLatin')
    ..addFont(Future.value(ByteData.sublistView(latin)));
  await latinLoader.load();
  final bytes = File(
    '/usr/share/fonts/truetype/droid/DroidSansFallbackFull.ttf',
  ).readAsBytesSync();
  final loader = FontLoader('Zh')
    ..addFont(Future.value(ByteData.sublistView(bytes)));
  await loader.load();
  final icons = File(
    '/home/ubuntu/sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  if (icons.existsSync()) {
    final iconLoader = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
    await iconLoader.load();
  }
}

void main() {
  setUpAll(_loadChineseFont);
  final items = [
    {
      'name': '白细胞',
      'value': '4.84',
      'low': '3.50',
      'high': '9.50',
      'reference': '3.50–9.50',
    },
    {
      'name': '血红蛋白',
      'value': '108',
      'low': '115',
      'high': '150',
      'reference': '115–150',
    },
    {'name': '红细胞压积', 'value': '32.1', 'flag': '↓', 'reference': '40–50'},
    {
      'name': '血小板',
      'value': '210',
      'low': '125',
      'high': '350',
      'reference': '125–350',
    },
  ].map((item) => Map<String, dynamic>.from(item)).toList();

  testWidgets('blood items open comparison and show recorded values', (
    tester,
  ) async {
    final opened = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: 'Zh'),
        home: Scaffold(
          backgroundColor: paper,
          body: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              ReportItemTiles(
                items: items,
                onOpen: (item) => opened.add('${item['name']}'),
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('点开一项，看历次记下的数字和参考范围。'), findsOneWidget);
    expect(find.byType(V6Chevron), findsNWidgets(4));
    expect(find.byType(InkWell), findsNWidgets(4));
    expect(find.text('参考 3.50–9.50'), findsOneWidget);
    expect(find.textContaining('↓'), findsOneWidget);

    await tester.tap(find.text('白细胞'));
    await tester.tap(find.text('血小板'));
    await tester.pump();
    expect(opened, ['白细胞', '血小板']);

    await tester.tap(find.text('血红蛋白'));
    await tester.tap(find.text('红细胞压积'));
    await tester.pump();
    expect(opened, ['白细胞', '血小板', '血红蛋白', '红细胞压积']);
    expect(itemOpensComparison(items[2]), isTrue);
    expect(canonicalId('红细胞压积'), isNull);
  });

  testWidgets(
    'screenshots show tappable abnormal rows and a declined report',
    (tester) async {
      Future<void> shoot(String name) async {
        await tester.pump();
        await expectLater(
          find.byKey(const Key('shot')),
          matchesGoldenFile('goldens/$name.png'),
        );
      }

      await tester.binding.setSurfaceSize(const Size(390, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            fontFamily: 'ReportLatin',
            fontFamilyFallback: const ['Zh'],
          ),
          home: Scaffold(
            key: const Key('shot'),
            backgroundColor: paper,
            body: ListView(
              padding: const EdgeInsets.fromLTRB(18, 24, 18, 24),
              children: [
                const Text(
                  '血常规',
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: paperInk,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  '12月8日 · 华西医院',
                  style: TextStyle(color: paperMuted),
                ),
                const SizedBox(height: 12),
                const Text(
                  '识别出 4 项',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: paperInk,
                  ),
                ),
                const SizedBox(height: 8),
                ReportItemTiles(items: items, onOpen: (_) {}),
              ],
            ),
          ),
        ),
      );
      await shoot('blood-routine-abnormal-tap');

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            fontFamily: 'ReportLatin',
            fontFamilyFallback: const ['Zh'],
          ),
          home: Scaffold(
            key: const Key('shot'),
            backgroundColor: Colors.white,
            body: ReportDeclineSheet(
              data: const {
                'title': '胸部CT',
                'support': 'unsupported',
                'category': '其他',
              },
              onKeep: _noop,
              onSkip: _noop,
            ),
          ),
        ),
      );
      expect(find.text('胸部CT'), findsOneWidget);
      expect(
        find.text(
          '胸部CT报告我们本着可靠的原则不识别内容，整体作为文档保存，需要时可随时调阅',
        ),
        findsOneWidget,
      );
      expect(find.text(unsupportedReportKinds), findsOneWidget);
      expect(find.text('这份先不逐项识别'), findsNothing);
      expect(find.text('留下原件'), findsOneWidget);
      await shoot('unsupported-report-declined');
    },
    skip: !const bool.fromEnvironment('REPORT_SHOTS'),
  );
}

void _noop() {}
