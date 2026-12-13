import 'dart:async';

import 'package:as_usual/capture.dart';
import 'package:as_usual/photo_edit.dart';
import 'package:as_usual/photo_quality.dart';
import 'package:as_usual/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:supabase_flutter/supabase_flutter.dart';

Uint8List jpg(img.Image image) => Uint8List.fromList(img.encodeJpg(image, quality: 90));

img.Image solid(int width, int height, int r, int g, int b) {
  final image = img.Image(width: width, height: height, numChannels: 3);
  img.fill(image, color: img.ColorRgb8(r, g, b));
  return image;
}

img.Image redBlue(int width, int height) {
  final image = solid(width, height, 220, 0, 0);
  for (var y = 0; y < height; y++) {
    for (var x = width ~/ 2; x < width; x++) {
      image.setPixelRgb(x, y, 0, 0, 220);
    }
  }
  return image;
}

img.Image split(int width, int height, int dark, int light) {
  final image = solid(width, height, dark, dark, dark);
  for (var y = 0; y < height; y++) {
    for (var x = width ~/ 2; x < width; x++) {
      image.setPixelRgb(x, y, light, light, light);
    }
  }
  return image;
}

img.Image mustDecode(Uint8List bytes) {
  final image = img.decodeImage(bytes);
  expect(image, isNotNull);
  return image!;
}

double meanLuma(img.Image image) {
  var sum = 0.0;
  var n = 0;
  for (final pixel in image) {
    sum += img.getLuminance(pixel);
    n++;
  }
  return sum / n;
}

double sideMean(img.Image image, {required bool left}) {
  final x0 = left ? 0 : (image.width * 3) ~/ 4;
  final x1 = left ? image.width ~/ 4 : image.width;
  final y0 = image.height ~/ 4;
  final y1 = (image.height * 3) ~/ 4;
  var sum = 0.0;
  var n = 0;
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      sum += img.getLuminance(image.getPixel(x, y));
      n++;
    }
  }
  return sum / n;
}

double maxNeighborGap(img.Image image) {
  var gap = 0.0;
  for (var y = 0; y < image.height; y++) {
    for (var x = 1; x < image.width; x++) {
      final delta = (img.getLuminance(image.getPixel(x, y)) -
              img.getLuminance(image.getPixel(x - 1, y)))
          .abs();
      if (delta > gap) gap = delta.toDouble();
    }
  }
  return gap;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('crop keeps the framed part and drops the rest', () {
    final image = solid(40, 30, 0, 0, 220);
    for (var y = 8; y < 24; y++) {
      for (var x = 10; x < 28; x++) {
        image.setPixelRgb(x, y, 220, 0, 0);
      }
    }
    final cut = mustDecode(cropPhoto(jpg(image), const PixelCrop(12, 10, 14, 12)));
    expect(cut.width, 14);
    expect(cut.height, 12);
    for (final pixel in cut) {
      expect(pixel.r, greaterThan(180));
      expect(pixel.g, lessThan(40));
      expect(pixel.b, lessThan(40));
    }
  });

  test('crop clamps a box that runs past the photo and rejects an empty box', () {
    final bytes = jpg(solid(40, 30, 20, 20, 20));
    final full = mustDecode(cropPhoto(bytes, const PixelCrop(-8, -8, 200, 200)));
    expect(full.width, 40);
    expect(full.height, 30);
    expect(() => cropPhoto(bytes, const PixelCrop(4, 4, 0, 8)), throwsStateError);
    expect(
      () => cropPhoto(Uint8List.fromList(const [1, 2, 3, 4]), const PixelCrop(0, 0, 2, 2)),
      throwsStateError,
    );
  });

  test('clarity raises contrast and edge strength without inventing detail', () {
    final blocks = split(80, 40, 100, 160);
    final beforeGap = maxNeighborGap(blocks);
    final beforeSpan = sideMean(blocks, left: false) - sideMean(blocks, left: true);
    final tuned = tuneImage(blocks, const PhotoTune(clarity: 1));
    expect(maxNeighborGap(tuned), greaterThan(beforeGap));
    expect(
      sideMean(tuned, left: false) - sideMean(tuned, left: true),
      greaterThan(beforeSpan),
    );

    final saved = mustDecode(clarifyPhoto(jpg(blocks), const PhotoTune(clarity: 1)));
    final savedSpan = sideMean(saved, left: false) - sideMean(saved, left: true);
    final original = mustDecode(jpg(blocks));
    expect(
      savedSpan,
      greaterThan(sideMean(original, left: false) - sideMean(original, left: true)),
    );

    final flat = mustDecode(
      clarifyPhoto(jpg(solid(32, 32, 128, 128, 128)), const PhotoTune(clarity: 1)),
    );
    var low = 999.0;
    var high = -1.0;
    for (final pixel in flat) {
      final luma = img.getLuminance(pixel);
      if (luma < low) low = luma.toDouble();
      if (luma > high) high = luma.toDouble();
    }
    expect(high - low, lessThan(2));
  });

  test('brightness can lift or lower a photo and an untouched tune keeps the bytes', () {
    final bytes = jpg(solid(24, 24, 110, 110, 110));
    final before = meanLuma(mustDecode(bytes));
    expect(
      meanLuma(mustDecode(clarifyPhoto(bytes, const PhotoTune(brightness: 1)))),
      greaterThan(before + 20),
    );
    expect(
      meanLuma(mustDecode(clarifyPhoto(bytes, const PhotoTune(brightness: -1)))),
      lessThan(before - 20),
    );
    expect(identical(clarifyPhoto(bytes, const PhotoTune()), bytes), isTrue);
  });

  test('a raw pdf page cannot be framed the way a photo can', () {
    expect(canFramePage(pdf: false), isTrue);
    expect(canFramePage(pdf: true), isFalse);
  });

  test('the dark and blur warnings stay as they are', () {
    expect(photoIssueText(PhotoIssue.dark), '这张照片太暗，字看不清。可以重拍，或转一下再认。');
    expect(photoIssueText(PhotoIssue.blur), '这张照片太糊，字看不清。可以重拍，或转一下再认。');
  });

  test('the crop frame stays inside the photo and maps back to pixels', () {
    final bounds = const PhotoFrame(0, 0, 200, 120);
    final start = const PhotoFrame(20, 16, 100, 60);
    final moved = dragFrame(
      start: start,
      handle: FrameHandle.move,
      dx: -80,
      dy: -40,
      bounds: bounds,
      minSize: 40,
    );
    expect(moved.left, 0);
    expect(moved.top, 0);
    expect(moved.width, 100);
    expect(moved.height, 60);

    final shrunk = dragFrame(
      start: start,
      handle: FrameHandle.left,
      dx: 500,
      dy: 0,
      bounds: bounds,
      minSize: 36,
    );
    expect(shrunk.width, 36);
    expect(shrunk.right, start.right);

    final fitted = fittedFrame(300, 200, 100, 50);
    expect(fitted.width, 300);
    expect(fitted.height, 150);
    expect(fitted.top, 25);
    final pixels = frameToPixels(
      const PhotoFrame(0, 25, 150, 150),
      fitted,
      100,
      50,
    );
    expect(pixels.x, 0);
    expect(pixels.y, 0);
    expect(pixels.width, 50);
    expect(pixels.height, 50);

    expect(
      frameHandle(start, start.right - 2, start.top + start.height / 2, slop: 28),
      FrameHandle.right,
    );
    expect(frameHandle(start, start.left, start.top, slop: 28), FrameHandle.topLeft);
    expect(
      frameHandle(
        start,
        start.left + start.width / 2,
        start.top + start.height / 2,
        slop: 28,
      ),
      FrameHandle.move,
    );
  });

  testWidgets('preview keeps the old actions and crops the current photo', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final page = ShotPage(
      bytes: jpg(redBlue(120, 80)),
      mime: 'image/jpeg',
      label: '第 1 页',
    );
    await _pumpCapture(tester, [page]);

    expect(find.text('左转'), findsOneWidget);
    expect(find.text('右转'), findsOneWidget);
    expect(find.text('重拍'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);
    expect(find.text('加一页'), findsOneWidget);
    expect(find.text('裁剪'), findsOneWidget);
    expect(find.text('调清楚'), findsOneWidget);
    expect(tester.widget<TextButton>(find.byKey(const Key('capture_rotate_left'))).onPressed, isNotNull);
    expect(tester.widget<FilledButton>(find.byKey(const Key('capture_crop'))).onPressed, isNotNull);

    await tester.tap(find.byKey(const Key('capture_crop')));
    await _settle(tester);
    expect(find.text(cropHintText), findsOneWidget);
    expect(find.text('就留这块'), findsOneWidget);

    final surface = tester.getRect(find.byKey(const Key('crop_surface')));
    final box = tester.getRect(find.byKey(const Key('crop_box')));
    final fitted = fittedFrame(surface.width, surface.height, 120, 80);
    final targetX = surface.left + fitted.left + fitted.width * 0.42;
    final gesture = await tester.startGesture(Offset(box.right - 4, box.center.dy));
    await gesture.moveBy(Offset(targetX - box.right, 0));
    await gesture.up();
    await tester.pump();

    await tester.tap(find.byKey(const Key('crop_confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    await _settle(tester);

    expect(page.edited, isTrue);
    expect(page.mime, 'image/jpeg');
    final cut = mustDecode(page.bytes);
    expect(cut.width, lessThan(80));
    expect(cut.width, greaterThan(20));
    for (final pixel in cut) {
      if (pixel.r <= 160 || pixel.b >= 80) {
        fail('cropped pixel is not the red side: ${pixel.r},${pixel.g},${pixel.b}');
      }
    }
    expect(find.text('开始识别'), findsOneWidget);
  });

  testWidgets('clarify replaces the page and reset keeps the original bytes', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final original = jpg(split(80, 40, 100, 160));
    final page = ShotPage(bytes: original, mime: 'image/jpeg', label: '第 1 页');
    await _pumpCapture(tester, [page]);

    await tester.tap(find.byKey(const Key('capture_clarify')));
    await _settle(tester);
    expect(find.textContaining(clarityLimitText), findsOneWidget);
    expect(find.text('清楚'), findsOneWidget);
    expect(find.text('亮度'), findsOneWidget);
    expect(find.text('还原'), findsOneWidget);
    expect(
      tester.widget<Slider>(find.byKey(const Key('clarity_slider'))).value,
      closeTo(defaultClarity, 0.001),
    );
    expect(tester.widget<Slider>(find.byKey(const Key('brightness_slider'))).value, 0);

    await tester.tap(find.byKey(const Key('clarity_confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    await _settle(tester);

    expect(page.edited, isTrue);
    final saved = mustDecode(page.bytes);
    final plain = mustDecode(original);
    expect(
      sideMean(saved, left: false) - sideMean(saved, left: true),
      greaterThan(sideMean(plain, left: false) - sideMean(plain, left: true)),
    );

    page.edited = false;
    page.bytes = original;
    await tester.tap(find.byKey(const Key('capture_clarify')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('clarity_reset')));
    await _settle(tester);
    expect(tester.widget<Slider>(find.byKey(const Key('clarity_slider'))).value, 0);
    await tester.tap(find.byKey(const Key('clarity_confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    await _settle(tester);
    expect(page.edited, isFalse);
    expect(identical(page.bytes, original), isTrue);
  });

  testWidgets('brightness slider makes the kept photo lighter', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final original = jpg(solid(32, 32, 110, 110, 110));
    final page = ShotPage(bytes: original, mime: 'image/jpeg', label: '第 1 页');
    await _pumpCapture(tester, [page]);
    await tester.tap(find.byKey(const Key('capture_clarify')));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('clarity_reset')));
    await _settle(tester);
    final slider = tester.getRect(find.byKey(const Key('brightness_slider')));
    final gesture = await tester.startGesture(slider.center);
    await gesture.moveBy(Offset(slider.width * 0.4, 0));
    await gesture.up();
    await _settle(tester);
    expect(
      tester.widget<Slider>(find.byKey(const Key('brightness_slider'))).value,
      greaterThan(0.4),
    );
    await tester.tap(find.byKey(const Key('clarity_confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    await _settle(tester);
    expect(meanLuma(mustDecode(page.bytes)), greaterThan(meanLuma(mustDecode(original)) + 8));
  });

  testWidgets('a pdf page that never became an image cannot be cropped or clarified', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const channel = MethodChannel('net.nfet.printing');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'rasterPdf') {
        final job = (call.arguments as Map)['job'];
        scheduleMicrotask(() {
          tester.binding.defaultBinaryMessenger.handlePlatformMessage(
            channel.name,
            StandardMethodCodec().encodeMethodCall(
              MethodCall('onPageRasterEnd', {'job': job}),
            ),
            (_) {},
          );
        });
      }
      return null;
    });
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });

    final page = ShotPage(
      bytes: Uint8List.fromList('%PDF-not-really'.codeUnits),
      mime: 'application/pdf',
      label: '报告.pdf',
    );
    await _pumpCapture(tester, [page]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('这一页的内容没有画出来。'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const Key('capture_crop'))).onPressed, isNull);
    expect(tester.widget<FilledButton>(find.byKey(const Key('capture_clarify'))).onPressed, isNull);
    expect(tester.widget<TextButton>(find.byKey(const Key('capture_rotate_left'))).onPressed, isNull);
    expect(tester.widget<TextButton>(find.byKey(const Key('capture_retake'))).onPressed, isNotNull);
    expect(tester.widget<TextButton>(find.byKey(const Key('capture_delete'))).onPressed, isNotNull);
    expect(tester.widget<TextButton>(find.byKey(const Key('capture_add'))).onPressed, isNotNull);
    expect(page.pdf, isTrue);
  });

  testWidgets('the preview tools still fit when the text is larger', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final page = ShotPage(
      bytes: jpg(solid(16, 16, 180, 180, 180)),
      mime: 'image/jpeg',
      label: '第 1 页',
    );
    await _pumpCapture(tester, [page], scale: 1.22);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('裁剪'), findsOneWidget);
    expect(find.text('加一页'), findsOneWidget);
    expect(find.text('开始识别'), findsOneWidget);

    await tester.tap(find.byKey(const Key('capture_crop')));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('就留这块'), findsOneWidget);
    await tester.tap(find.byKey(const Key('crop_cancel')));
    await _settle(tester);

    await tester.tap(find.byKey(const Key('capture_clarify')));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.textContaining(clarityLimitText), findsOneWidget);
    expect(find.text('用这张'), findsOneWidget);
  });
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _pumpCapture(
  WidgetTester tester,
  List<ShotPage> pages, {
  double scale = 1,
}) async {
  final store = RecordStore(
    SupabaseClient(
      'https://example.supabase.co',
      'public-anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: CapturePage(store: store, pages: pages),
    ),
  );
  await tester.pump();
}
