import 'dart:typed_data';

import 'package:as_usual/domain.dart';
import 'package:as_usual/family.dart';
import 'package:as_usual/main.dart';
import 'package:as_usual/photo_edit.dart';
import 'package:as_usual/photo_edit_ui.dart';
import 'package:as_usual/plan.dart';
import 'package:as_usual/store.dart';
import 'package:as_usual/tab_guide.dart';
import 'package:as_usual/today.dart';
import 'package:as_usual/ui_common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('the guide shows until it has been dismissed', () {
    expect(tabGuideShouldShow(null), isTrue);
    expect(tabGuideShouldShow(''), isTrue);
    expect(tabGuideShouldShow('0'), isTrue);
    expect(tabGuideShouldShow('1'), isFalse);
  });

  testWidgets('system text scale reaches the app and is not clamped', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.7;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const App(problem: '还没有云端'));
    final scaler = MediaQuery.textScalerOf(tester.element(find.text('还没有云端')));
    expect(scaler.scale(100), closeTo(170, 0.2));
    expect(scaler.clamp(minScaleFactor: 1, maxScaleFactor: 1.2).scale(100), lessThan(140));
    expect(find.text('大字模式'), findsNothing);
    expect(find.text('如常'), findsNothing);
  });

  testWidgets('settings no longer offers an in-app large text switch', (tester) async {
    final store = RecordStore(
      SupabaseClient(
        'https://example.supabase.co',
        'public-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => openSettings(context, store, () async {}),
              child: const Text('打开设置'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开设置'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('大字模式'), findsNothing);
    expect(find.text('家庭版'), findsWidgets);
    expect(find.text('我们的承诺'), findsOneWidget);
  });

  testWidgets('the first-open guide names each tab and does not block the page', (tester) async {
    var dismissed = 0;
    var used = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              TabGuideCard(onDismiss: () => dismissed++),
              TextButton(onPressed: () => used++, child: const Text('去今天')),
            ],
          ),
        ),
      ),
    );
    expect(find.text(tabGuideTitle), findsOneWidget);
    for (final item in tabGuideItems) {
      expect(find.textContaining(item.tab), findsWidgets);
      expect(find.textContaining(item.detail), findsOneWidget);
    }
    expect(find.text(tabGuidePlus), findsOneWidget);
    final copy = tabGuideItems.map((item) => '${item.tab}${item.detail}').join(tabGuidePlus);
    expect(copy.contains('患者'), isFalse);
    expect(copy.contains('病人'), isFalse);
    expect(copy.contains('病患'), isFalse);
    expect(copy.contains('生病'), isFalse);

    await tester.tap(find.text('去今天'));
    await tester.pump();
    expect(used, 1);
    expect(dismissed, 0);

    await tester.tap(find.text(tabGuideDismissLabel));
    await tester.pump();
    expect(dismissed, 1);
  });

  testWidgets('main chrome holds at a large system text scale', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(320, 640));
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              Builder(
                builder: (context) => SizedBox(
                  height: memberBarHeight(MediaQuery.textScalerOf(context)),
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      ChoiceChip(
                        avatar: const Icon(Icons.person, size: 18),
                        label: const Text('我'),
                        selected: true,
                        showCheckmark: false,
                        onSelected: (_) {},
                      ),
                      ActionChip(
                        label: const Text('＋', style: TextStyle(fontSize: 18)),
                        onPressed: () {},
                      ),
                    ],
                  ),
                ),
              ),
              DateBlock(DateTime(2026, 12, 13)),
              CourseProgress(
                name: '康复理疗',
                items: [
                  Record('a', 'reminder', {'date': '2099-01-02', 'done': false}, 1),
                  Record('b', 'reminder', {'date': '2099-01-09', 'done': false}, 1),
                  Record('c', 'reminder', {'date': '2099-01-16', 'done': false}, 1),
                ],
              ),
            ],
          ),
          bottomNavigationBar: HomeNavBar(tab: 0, onSelect: (_) {}),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('今天'), findsOneWidget);
    expect(find.text('报告'), findsOneWidget);
    expect(find.text('就诊'), findsOneWidget);
    expect(find.text('日程'), findsOneWidget);
    expect(find.text('康复理疗进度'), findsOneWidget);
  });

  testWidgets('back and cancel controls sit in the top-left', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(360, 700));
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final photo = Uint8List.fromList(
      img.encodeJpg(
        img.Image(width: 16, height: 16, numChannels: 3),
        quality: 80,
      ),
    );

    await tester.pumpWidget(MaterialApp(home: PhotoCropPage(bytes: photo)));
    await tester.pump();
    expect(find.text('取消'), findsOneWidget);
    expectLeading(tester, find.byKey(const Key('crop_cancel')), find.byType(Scaffold));
    expect(tester.getTopLeft(find.text('取消')).dy, lessThan(tester.getTopLeft(find.text(cropHintText)).dy));

    await tester.pumpWidget(MaterialApp(home: PhotoClarityPage(bytes: photo)));
    await tester.pump();
    expect(find.text('取消'), findsOneWidget);
    expectLeading(tester, find.byKey(const Key('clarity_cancel')), find.byType(Scaffold));

    await tester.pumpWidget(
      MaterialApp(home: PhotoCropPage(bytes: Uint8List.fromList(const [1, 2, 3]))),
    );
    await tester.pump();
    expect(find.text('返回'), findsOneWidget);
    expect(find.text('取消'), findsNothing);
    expectLeading(tester, find.byKey(const Key('dismiss_back')), find.byType(Scaffold));
    expect(
      tester.getTopLeft(find.text('返回')).dy,
      lessThan(tester.getTopLeft(find.text('这张照片裁不了，请重拍。')).dy),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => confirm(context, '删掉这一笔？', '删掉后不能恢复。', ok: '删除'),
              child: const Text('询问'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('询问'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('取消'), findsOneWidget);
    final cancel = tester.getRect(find.byKey(const Key('confirm_cancel')));
    final dialog = tester.getRect(find.byType(AlertDialog));
    expect(cancel.center.dx, lessThan(dialog.center.dx));
    expect(cancel.top, lessThan(dialog.center.dy));
    expect(cancel.top, lessThan(tester.getTopLeft(find.text('删掉这一笔？')).dy));
    expect(tester.getTopLeft(find.text('取消')).dy, lessThan(tester.getTopLeft(find.text('删除')).dy));
    expect(tester.takeException(), isNull);
  });
}

void expectLeading(WidgetTester tester, Finder control, Finder surface) {
  final button = tester.getRect(control);
  final box = tester.getRect(surface);
  expect(button.left, lessThan(box.left + 28));
  expect(button.top, lessThan(box.top + 20));
}
