import 'dart:ui' as ui;

import 'package:as_usual/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Future<(int, int, int, int)> _pixel(WidgetTester tester, int x, int y) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('gradient_shot')),
  );
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  final i = (y * boundary.size.width.toInt() + x) * 4;
  return (bytes![i], bytes[i + 1], bytes[i + 2], bytes[i + 3]);
}

void main() {
  testWidgets(
    'deep green buttons fade from a warmer top to the journal green',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          home: Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: const Key('gradient_shot'),
                child: FilledButton(
                  onPressed: _noop,
                  clipBehavior: Clip.antiAlias,
                  style: FilledButton.styleFrom(
                    fixedSize: const Size(220, 54),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: EdgeInsets.zero,
                  ),
                  child: const Text('拍第一份报告'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final top = await _pixel(tester, 110, 4);
      final bottom = await _pixel(tester, 110, 49);
      final corner = await _pixel(tester, 2, 2);

      expect(corner.$4, 0, reason: 'rounded corner stays empty');
      expect(top.$2, greaterThan(bottom.$2), reason: 'top should be lighter');
      expect(top.$1, greaterThan(bottom.$1), reason: 'top should be warmer');
      expect(bottom.$1, inInclusiveRange(12, 22));
      expect(bottom.$2, inInclusiveRange(70, 86));
      expect(bottom.$3, inInclusiveRange(78, 92));
      expect(top.$1, inInclusiveRange(28, 48));
      expect(top.$2, inInclusiveRange(100, 125));
    },
  );

  testWidgets('a disabled deep green button stays a flat quiet fill', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: const Key('gradient_shot'),
              child: FilledButton(
                onPressed: null,
                style: FilledButton.styleFrom(
                  fixedSize: const Size(220, 54),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: EdgeInsets.zero,
                ),
                child: const Text('登录'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final top = await _pixel(tester, 110, 8);
    final bottom = await _pixel(tester, 110, 45);
    expect((top.$1 - bottom.$1).abs(), lessThan(3));
    expect((top.$2 - bottom.$2).abs(), lessThan(3));
    expect((top.$3 - bottom.$3).abs(), lessThan(3));
    expect((top.$1 - 0xe6).abs(), lessThan(4));
    expect((top.$2 - 0xd5).abs(), lessThan(4));
    expect((top.$3 - 0xc4).abs(), lessThan(4));
  });
}

void _noop() {}
