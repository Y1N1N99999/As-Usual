import 'dart:io';
import 'dart:ui' as ui;

import 'package:as_usual/docs.dart';
import 'package:as_usual/domain.dart';
import 'package:as_usual/paper.dart';
import 'package:as_usual/visit_prep.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
  const iconCandidates = [
    '/tmp/flutter-sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    '/home/ubuntu/sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ];
  for (final path in iconCandidates) {
    final icons = File(path);
    if (!icons.existsSync()) continue;
    final iconLoader = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
    await iconLoader.load();
    break;
  }
}

Future<void> _shoot(WidgetTester tester, String path) async {
  await tester.pump();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('shot')),
  );
  final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 2));
  final bytes = await tester.runAsync(
    () => image!.toByteData(format: ui.ImageByteFormat.png),
  );
  final png = bytes!.buffer.asUint8List();
  final targets = [path, '${Directory.systemTemp.path}/${path.split('/').last}'];
  var wrote = false;
  for (final target in targets) {
    try {
      final file = File(target);
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(png);
      wrote = true;
    } catch (_) {}
  }
  expect(wrote, isTrue, reason: 'screenshot $path');
}

void main() {
  setUpAll(_loadChineseFont);

  testWidgets('report details keep the CT name and the new decline copy', (
    tester,
  ) async {
    final data = <String, dynamic>{
      'category': '影像',
      'title': '胸部CT',
      'hospital': '华西医院',
      'date': '2026-12-08',
      'modality': 'CT',
      'site': '胸部',
      'findings': '右肺上叶见磨玻璃结节',
      'items': [
        {'name': '备注', 'value': '无'},
      ],
      'lesions': [
        {'location': '右肺上叶', 'size1': '8'},
      ],
    };
    normalizeRecognizedReport(data);
    expect(data['title'], '胸部CT');
    expect(data['findings'], '');
    expect(data['items'], isEmpty);
    expect(data['support'], 'unsupported');

    final explanation = unsupportedReportExplanation(data);
    await tester.binding.setSurfaceSize(const Size(390, 520));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          fontFamily: 'ReportLatin',
          fontFamilyFallback: const ['Zh'],
        ),
        home: RepaintBoundary(
          key: const Key('shot'),
          child: Scaffold(
            backgroundColor: paper,
            appBar: AppBar(
              backgroundColor: paper,
              foregroundColor: paperInk,
              title: const Text('报告详情'),
            ),
            body: ListView(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        reportTitle(data),
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          color: paperInk,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${weekdayLabel(data['date'])} · ${reportHospital(data)}',
                        style: const TextStyle(color: paperMuted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                UnsupportedReportNotice(data: data),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('报告详情'), findsOneWidget);
    expect(find.text('胸部CT'), findsOneWidget);
    expect(find.text(explanation), findsOneWidget);
    expect(find.text(unsupportedReportKinds), findsOneWidget);
    expect(find.textContaining('磨玻璃'), findsNothing);
    expect(find.text('这份先不逐项识别'), findsNothing);
    await _shoot(tester, '/opt/cursor/artifacts/report-details-title.png');

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          fontFamily: 'ReportLatin',
          fontFamilyFallback: const ['Zh'],
        ),
        home: RepaintBoundary(
          key: const Key('shot'),
          child: Scaffold(
            backgroundColor: paper,
            body: Align(
              alignment: Alignment.bottomCenter,
              child: Material(
                color: Colors.white,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
                child: ReportDeclineSheet(
                  data: data,
                  onKeep: () {},
                  onSkip: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('胸部CT'), findsWidgets);
    expect(find.text(explanation), findsOneWidget);
    expect(find.text(unsupportedReportKinds), findsOneWidget);
    expect(find.text('留下原件'), findsOneWidget);
    await _shoot(tester, '/opt/cursor/artifacts/report-decline-explanation.png');
  });

  testWidgets('visit prep drops the thin-record paragraph', (tester) async {
    final prep = buildVisitPrep(
      reminders: const [],
      docs: const [],
      visits: const [],
      meds: const [],
    );
    await tester.binding.setSurfaceSize(const Size(390, 320));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          fontFamily: 'ReportLatin',
          fontFamilyFallback: const ['Zh'],
        ),
        home: RepaintBoundary(
          key: const Key('shot'),
          child: Scaffold(
            backgroundColor: paper,
            appBar: AppBar(
              backgroundColor: paper,
              foregroundColor: paperInk,
              title: const Text('就诊包'),
            ),
            body: VisitPrepPanel(
              prep: prep,
              questionDrafts: const [],
              modelPrompts: const [],
              drafting: false,
              draftMessage: null,
              canEdit: true,
              onDraft: () {},
              onAdd: (_) {},
            ),
          ),
        ),
      ),
    );
    expect(find.text(prepSectionTitle), findsOneWidget);
    expect(find.text(prepDisclaimer), findsOneWidget);
    expect(find.textContaining('记下的还不多'), findsNothing);
    await _shoot(tester, '/opt/cursor/artifacts/visit-prep-empty.png');
  });
}
