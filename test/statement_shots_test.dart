import 'dart:io';
import 'dart:ui' as ui;

import 'package:as_usual/domain.dart';
import 'package:as_usual/statements.dart';
import 'package:as_usual/ui_common.dart';
import 'package:as_usual/visit_note.dart';
import 'package:as_usual/visit_prep.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _loadChineseFont() async {
  final latin = File('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf')
      .readAsBytesSync();
  final latinLoader = FontLoader('ReportLatin')
    ..addFont(Future.value(ByteData.sublistView(latin)));
  await latinLoader.load();
  final bytes = File(
    'assets/fonts/NotoSansSC-Regular.ttf',
  ).readAsBytesSync();
  final loader = FontLoader('Zh')
    ..addFont(Future.value(ByteData.sublistView(bytes)));
  await loader.load();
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
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(png);
  expect(file.existsSync(), isTrue);
}

ThemeData _theme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: teal,
      primary: teal,
      surface: pageBg,
    ),
    fontFamily: 'ReportLatin',
    fontFamilyFallback: const ['Zh'],
  );
  return base.copyWith(
    scaffoldBackgroundColor: pageBg,
    textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink),
    appBarTheme: const AppBarTheme(
      backgroundColor: pageBg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      foregroundColor: ink,
    ),
  );
}

Future<void> _pump(WidgetTester tester, Widget home) {
  return tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: _theme(),
      home: RepaintBoundary(key: const Key('shot'), child: home),
    ),
  );
}

void main() {
  setUpAll(_loadChineseFont);

  testWidgets('note detail drops the account disclaimer and titles the gist', (
    tester,
  ) async {
    const line = '他说说什么嘛？待会儿11点钟我就走了可以吗？';
    final data = <String, dynamic>{
      'date': '2026-12-11',
      'dur': 60,
      'title': visitDialogueTitle,
      'lines': [
        {'speaker': '0', 'start': 0, 'who': '其他', 'text': line},
      ],
      'sum': {'judge': <String>[], 'meds': <String>[], 'care': <String>[]},
      'todos': <Object>[],
    };
    final layout = layoutVisitNote(
      brief: briefOf(data),
      todos: visitTodos(data['todos']),
    );
    expect(layout.title, '12月11日 $visitEmptyGist');
    expect(layout.title, isNot(contains('诊断')));

    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(390, 1040));
    await _pump(
      tester,
      Scaffold(
        backgroundColor: pageBg,
        appBar: AppBar(title: const Text('看病笔记')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 40),
          children: [
            VisitNoteOrganized(
              layout: layout,
              meta:
                  '${weekdayLabel(data['date'])}，录音 ${((numeric(data['dur']) ?? 0) / 60).ceil()} 分钟',
            ),
            CardBox(
              padding: EdgeInsets.zero,
              child: const ExpansionTile(
                shape: Border(),
                title: Text(
                  '看原来的对话',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text('1 段'),
              ),
            ),
            const Row(
              children: [
                Icon(Icons.play_circle_fill, color: teal, size: 42),
                SizedBox(width: 4),
                Expanded(child: Text('听这次的录音', style: TextStyle(fontSize: 17))),
              ],
            ),
            const Text(
              '录音保存在你的账号里，只有你能听。',
              style: TextStyle(color: muted, fontSize: 13),
            ),
            TextButton(
              onPressed: () {},
              child: const Text('删除这条笔记', style: TextStyle(color: rose)),
            ),
          ],
        ),
      ),
    );
    expect(find.text('看病笔记'), findsOneWidget);
    expect(find.text('12月11日 周五，录音 1 分钟'), findsOneWidget);
    expect(find.text(layout.title), findsOneWidget);
    expect(find.text(visitDialogueTitle), findsNothing);
    expect(find.text(visitNoteNotice), findsOneWidget);
    expect(find.text(visitNoteFooter), findsOneWidget);
    expect(find.textContaining('转写和录音只留在这个账号里'), findsNothing);
    expect(find.textContaining('公开或发到网上'), findsNothing);
    expect(find.text('看原来的对话'), findsOneWidget);
    expect(find.text('听这次的录音'), findsOneWidget);
    await _shoot(tester, 'build/test-shots/note-detail.png');
  });

  testWidgets('recording sheet keeps only the doctor-permission line', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(390, 844));
    await _pump(
      tester,
      Scaffold(
        backgroundColor: Colors.black54,
        body: Align(
          alignment: Alignment.bottomCenter,
          child: Material(
            color: Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            clipBehavior: Clip.antiAlias,
            child: SheetFrame(
              title: '看病录音',
              children: [RecordingNotice(onStart: () {})],
            ),
          ),
        ),
      ),
    );
    expect(find.text('看病录音'), findsOneWidget);
    expect(find.text(recordingBeforeStart), findsOneWidget);
    expect(find.text(recordingStartLabel), findsOneWidget);
    expect(find.text('这段录音是给你自己回去回忆的。'), findsNothing);
    expect(find.textContaining('麦克风'), findsNothing);
    expect(find.textContaining('如常没有替'), findsNothing);
    expect(find.textContaining('公开或发到网上'), findsNothing);
    await tester.tap(find.text(recordingStartLabel));
    await _shoot(tester, 'build/test-shots/recording-sheet.png');
  });

  testWidgets('login statements carry the removed recording rules', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(390, 1180));
    await _pump(tester, const TermsPage());
    expect(find.text('用户协议'), findsOneWidget);
    expect(find.text(termsLead), findsOneWidget);
    for (final paragraph in termsRecordingParagraphs) {
      expect(find.text(paragraph), findsOneWidget);
    }
    expect(find.text('我们的承诺'), findsOneWidget);
    expect(find.textContaining('律师'), findsNothing);
    expect(find.textContaining('法律审查'), findsNothing);
    await _shoot(tester, 'build/test-shots/terms-page.png');
    await tester.scrollUntilVisible(
      find.text('1. ${promiseItems[0][0]}'),
      240,
      scrollable: find.byType(Scrollable),
    );
    expect(find.text('1. ${promiseItems[0][0]}'), findsOneWidget);
    expect(find.text(promiseItems[0][1]), findsOneWidget);
    expect(find.textContaining('我们不卖'), findsWidgets);
    expect(find.textContaining('阿里云百炼'), findsWidgets);
    expect(find.textContaining('不给任何第三方'), findsNothing);
    expect(find.textContaining('境内的服务器'), findsNothing);

    await _pump(tester, const PrivacyPage());
    expect(find.text('隐私政策'), findsOneWidget);
    expect(find.text(privacyLead), findsOneWidget);
    for (final paragraph in privacyRecordingParagraphs) {
      expect(find.text(paragraph), findsOneWidget);
    }
    expect(find.textContaining('律师'), findsNothing);
    expect(find.textContaining('中国北京'), findsWidgets);
    expect(find.textContaining('美国东部'), findsNothing);
    expect(find.textContaining('不是中国大陆'), findsNothing);
    await _shoot(tester, 'build/test-shots/privacy-page.png');
    await tester.scrollUntilVisible(
      find.text(promiseItems[4][1]),
      240,
      scrollable: find.byType(Scrollable),
    );
    expect(find.text('5. ${promiseItems[4][0]}'), findsOneWidget);
    expect(find.text(promiseItems[4][1]), findsOneWidget);
    expect(find.textContaining('中国北京'), findsWidgets);
  });

  test('promise items keep the shared Beijing wording', () {
    expect(promiseItems, [
      [
        '你和家人的健康资料，我们不卖',
        '当你使用报告识别、录音转写或就诊笔记整理功能时，我们会把这项功能所需的图片、音频或文字发送给阿里云百炼处理。',
      ],
      [
        '如果有广告，会清楚标明',
        '如常今后可能展示广告。我们会显著标注“广告”，并将广告与报告、就诊笔记和 AI 整理结果分开。整理健康资料的授权不包括广告投放。',
      ],
      [
        '帮你整理，诊疗由医生判断',
        '如常帮你记录、对比和设置提醒，不提供医疗诊断。我们会标明哪些内容由 AI 整理。AI 可能出错或遗漏，请对照原件或录音核实。涉及用药和治疗，请向医生确认。',
      ],
      [
        '资料可以导出，也可以删除',
        '你可以查阅、更正、导出或删除自己的资料，也可以单独删除报告原件、撤回同意或注销账号。如果法定保存期限未满，或技术上难以删除，我们对这部分资料只做存储和必要的安全保护。',
      ],
      [
        '资料存在哪里，家人能看什么',
        '如常的数据库部署在中国北京。就诊录音转写后，原始录音仍会保存在云端。家人只能在你授权的范围内查看共享资料，你可以随时取消共享。',
      ],
      [
        '规则有变化，提前告诉你',
        '个人信息处理规则有变化，我们会提前告诉你改了什么。依法需要重新征得同意的，只有在你同意后，我们才会按新方式处理。你可以拒绝，仍可使用不依赖这项处理的功能。',
      ],
      [
        '出现安全风险，及时处理',
        '如果个人信息发生或可能发生泄露、篡改或丢失，我们会立即采取补救措施，依法向主管部门报告并通知受影响的人。通知会说明发生了什么、可能的影响、我们采取的措施、你能做什么，以及如何联系我们。',
      ],
    ]);
  });
}
