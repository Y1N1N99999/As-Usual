import 'dart:typed_data';

import 'package:as_usual/domain.dart';
import 'package:as_usual/family.dart';
import 'package:as_usual/journal.dart';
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
  test('dismissing the old card still leaves the walkthrough due', () {
    expect(seenTabGuideKey, isNot(seenTabWalkthroughKey));
    expect(
      tabWalkthroughShouldShow(previousCard: '1', walkthrough: null),
      isTrue,
    );
    expect(
      tabWalkthroughShouldShow(previousCard: '1', walkthrough: ''),
      isTrue,
    );
    expect(
      tabWalkthroughShouldShow(previousCard: null, walkthrough: null),
      isTrue,
    );
    expect(
      tabWalkthroughShouldShow(previousCard: '1', walkthrough: '1'),
      isFalse,
    );
    expect(tabWalkthroughShouldShow(walkthrough: '1'), isFalse);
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

  testWidgets('the walkthrough steps one tab at a time and drops the old card', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(360, 700));
    final finished = <int>[];
    final tabs = [
      const Rect.fromLTWH(0, 630, 72, 56),
      const Rect.fromLTWH(72, 630, 72, 56),
      const Rect.fromLTWH(216, 630, 72, 56),
      const Rect.fromLTWH(288, 630, 72, 56),
    ];
    const heading = Rect.fromLTWH(24, 280, 180, 28);

    Future<void> pump() {
      return tester.pumpWidget(
        MaterialApp(
          home: TabWalkthrough(
            tabRects: tabs,
            headingRect: heading,
            onFinished: () => finished.add(1),
          ),
        ),
      );
    }

    await pump();
    expect(find.text('这四个页面可以这样用'), findsNothing);
    expect(find.textContaining('中间的加号'), findsNothing);
    expect(walkSteps.map((step) => step.tab), [0, 1, 2, 3]);
    expect(walkSteps.map((step) => step.copy), [
      '想到什么，就写一句。',
      '检查报告收在这里',
      '要带什么、想问什么，先写在这儿。',
      '该检查、该吃药、该康复，都替你记着',
    ]);
    expect(
      walkSteps.where((step) => step.besideHeading).map((step) => step.tab),
      [0],
    );
    expect(find.text(walkSteps[0].copy), findsOneWidget);
    expect(find.text(walkSteps[1].copy), findsNothing);
    expect(find.text(walkNextLabel), findsOneWidget);
    expect(find.text(walkSkipLabel), findsOneWidget);
    expect(find.text(walkDoneLabel), findsNothing);
    final bubble = tester.getTopLeft(find.text(walkSteps[0].copy));
    expect(bubble.dy, greaterThan(heading.bottom));

    final scrimTop = tester.getTopLeft(find.byKey(const Key('walk_scrim')));
    await tester.tapAt(scrimTop + const Offset(16, 24));
    await tester.pump();
    expect(find.text(walkSteps[0].copy), findsOneWidget);
    expect(finished, isEmpty);

    await tester.tap(find.text(walkNextLabel));
    await tester.pump();
    expect(find.text(walkSteps[1].copy), findsOneWidget);
    expect(find.text(walkSteps[0].copy), findsNothing);
    expect(find.text(walkNextLabel), findsOneWidget);
    expect(find.text(walkSkipLabel), findsOneWidget);
    expect(find.text(walkDoneLabel), findsNothing);

    await tester.tap(find.text(walkNextLabel));
    await tester.pump();
    expect(find.text(walkSteps[2].copy), findsOneWidget);
    expect(find.text(walkNextLabel), findsOneWidget);
    expect(find.text(walkSkipLabel), findsOneWidget);
    expect(find.text(walkDoneLabel), findsNothing);

    await tester.tap(find.text(walkNextLabel));
    await tester.pump();
    expect(find.text(walkSteps[3].copy), findsOneWidget);
    expect(walkSteps[3].besideHeading, isFalse);
    expect(find.text(walkDoneLabel), findsOneWidget);
    expect(find.text(walkSkipLabel), findsNothing);
    expect(find.text(walkNextLabel), findsNothing);
    expect(finished, isEmpty);

    await tester.tap(find.text(walkDoneLabel));
    await tester.pump();
    expect(finished, [1]);
  });

  testWidgets('skip on an earlier step ends the walkthrough', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(360, 700));
    final finished = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: TabWalkthrough(
          tabRects: const [
            Rect.fromLTWH(0, 630, 72, 56),
            Rect.fromLTWH(72, 630, 72, 56),
            Rect.fromLTWH(216, 630, 72, 56),
            Rect.fromLTWH(288, 630, 72, 56),
          ],
          onFinished: () => finished.add(1),
        ),
      ),
    );

    await tester.tap(find.text(walkNextLabel));
    await tester.pump();
    await tester.tap(find.text(walkNextLabel));
    await tester.pump();
    expect(find.text('要带什么、想问什么，先写在这儿。'), findsOneWidget);
    expect(find.text(walkSkipLabel), findsOneWidget);
    expect(find.text(walkDoneLabel), findsNothing);

    await tester.tap(find.text(walkSkipLabel));
    await tester.pump();
    expect(finished, [1]);
  });

  testWidgets('the walkthrough stays readable at a large text size', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(320, 640));
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        home: TabWalkthrough(
          tabRects: const [
            Rect.fromLTWH(0, 560, 60, 64),
            Rect.fromLTWH(60, 560, 60, 64),
            Rect.fromLTWH(196, 560, 60, 64),
            Rect.fromLTWH(256, 560, 60, 64),
          ],
          onFinished: () {},
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text(walkSteps[0].copy), findsOneWidget);
    expect(find.text(walkNextLabel), findsOneWidget);
    expect(find.text(walkSkipLabel), findsOneWidget);
    expect(find.text(walkDoneLabel), findsNothing);
  });

  testWidgets('only the today-page hint sentence is removed', (tester) async {
    final store = _GuideStore(
      SupabaseClient(
        'https://example.supabase.co',
        'public-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      ),
    );
    store.members = [
      Member('m1', 'user-1', '我', '本人', memberColors.first, true),
    ];
    store.currentId = 'm1';
    store.selfId = 'm1';
    store.loading = false;
    clientStop(store);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TodayTab(store: store, onReschedule: () async {}),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('写随记'), findsOneWidget);
    expect(find.text('想到什么就写什么，也可以直接说。'), findsNothing);

    await tester.pumpWidget(MaterialApp(home: JournalPage(store: store)));
    await tester.pump();
    expect(find.text('想到什么就写什么。'), findsOneWidget);
    expect(find.text('想到什么就写什么，也可以直接说。'), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ListView(children: addChoices(context, store)),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('想到什么写什么'), findsOneWidget);
    expect(find.textContaining('也可以直接说'), findsNothing);
    expect(find.text('想到什么就写什么，也可以直接说。'), findsNothing);
    clientStop(store);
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
          bottomNavigationBar: HomeNavBar(tab: 0, onSelect: (_) {}, onAdd: () {}),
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

class _GuideStore extends RecordStore {
  _GuideStore(super.client);

  @override
  String get uid => 'user-1';

  @override
  Future<void> refreshStatus() async {}
}

void clientStop(RecordStore store) {
  store.client.auth.stopAutoRefresh();
}

void expectLeading(WidgetTester tester, Finder control, Finder surface) {
  final button = tester.getRect(control);
  final box = tester.getRect(surface);
  expect(button.left, lessThan(box.left + 28));
  expect(button.top, lessThan(box.top + 20));
}
