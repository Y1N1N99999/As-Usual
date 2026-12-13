import 'package:as_usual/capture.dart';
import 'package:as_usual/photo_edit.dart';
import 'package:as_usual/store.dart';
import 'package:as_usual/ui_common.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:supabase_flutter/supabase_flutter.dart';

Uint8List _jpg() {
  final image = img.Image(width: 24, height: 16, numChannels: 3);
  img.fill(image, color: img.ColorRgb8(180, 40, 40));
  return Uint8List.fromList(img.encodeJpg(image, quality: 80));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final taps = <String>[];

  setUp(() {
    taps.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            taps.add('${call.arguments}');
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  test('a press is one light tap, and a disabled press stays quiet', () {
    var ran = 0;
    lightPress(() => ran++)!();
    lightSelect<String>((_) => ran++)!('邮箱');
    expect(ran, 2);
    expect(taps, [
      'HapticFeedbackType.lightImpact',
      'HapticFeedbackType.lightImpact',
    ]);
    expect(lightPress(null), isNull);
    expect(lightSelect<int>(null), isNull);
  });

  testWidgets('filled, text, icon, and big buttons each tap once', (
    tester,
  ) async {
    var filled = 0, text = 0, icon = 0, big = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              FilledButton(
                onPressed: lightPress(() => filled++),
                child: const Text('实心'),
              ),
              TextButton(
                onPressed: lightPress(() => text++),
                child: const Text('文字'),
              ),
              IconButton(
                onPressed: lightPress(() => icon++),
                icon: const Icon(Icons.add),
              ),
              BigButton('保存', onPressed: () => big++),
              const TextButton(onPressed: null, child: Text('停')),
              const BigButton('请稍候…', onPressed: null),
            ],
          ),
        ),
      ),
    );
    taps.clear();

    await tester.tap(find.text('实心'));
    await tester.tap(find.text('文字'));
    await tester.tap(find.byIcon(Icons.add));
    await tester.tap(find.text('保存'));
    await tester.tap(find.text('停'));
    await tester.tap(find.text('请稍候…'));
    await tester.pump();

    expect(filled, 1);
    expect(text, 1);
    expect(icon, 1);
    expect(big, 1);
    expect(taps, List.filled(4, 'HapticFeedbackType.lightImpact'));
  });

  testWidgets('preview tools still open and each press is one light tap', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final page = ShotPage(bytes: _jpg(), mime: 'image/jpeg', label: '第 1 页');
    final store = RecordStore(
      SupabaseClient(
        'https://example.supabase.co',
        'public-anon-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: CapturePage(store: store, pages: [page]),
      ),
    );
    await tester.pump();
    taps.clear();

    for (final label in ['左转', '右转', '重拍', '删除', '加一页', '裁剪', '调清楚']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(
      tester
          .widget<TextButton>(find.byKey(const Key('capture_rotate_left')))
          .onPressed,
      isNotNull,
    );
    expect(
      tester
          .widget<TextButton>(find.byKey(const Key('capture_rotate_right')))
          .onPressed,
      isNotNull,
    );
    expect(
      tester
          .widget<TextButton>(find.byKey(const Key('capture_retake')))
          .onPressed,
      isNotNull,
    );
    expect(
      tester
          .widget<TextButton>(find.byKey(const Key('capture_delete')))
          .onPressed,
      isNotNull,
    );
    expect(
      tester.widget<TextButton>(find.byKey(const Key('capture_add'))).onPressed,
      isNotNull,
    );

    await tester.tap(find.byKey(const Key('capture_crop')));
    await _settle(tester);
    expect(find.text(cropHintText), findsOneWidget);
    expect(find.text('就留这块'), findsOneWidget);
    expect(taps, ['HapticFeedbackType.lightImpact']);

    await tester.tap(find.byKey(const Key('crop_cancel')));
    await _settle(tester);
    expect(find.text('裁剪'), findsOneWidget);
    expect(find.text('调清楚'), findsOneWidget);
    expect(taps, [
      'HapticFeedbackType.lightImpact',
      'HapticFeedbackType.lightImpact',
    ]);

    await tester.tap(find.byKey(const Key('capture_clarify')));
    await _settle(tester);
    expect(find.textContaining(clarityLimitText), findsOneWidget);
    expect(find.text('用这张'), findsOneWidget);
    expect(find.text('还原'), findsOneWidget);
    expect(taps, List.filled(3, 'HapticFeedbackType.lightImpact'));
  });
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}
