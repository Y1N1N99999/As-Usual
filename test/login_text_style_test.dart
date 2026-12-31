import 'package:as_usual/main.dart' show Login, appTheme;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

const _fallbackRed = Color(0xD0FF0000);
const _fallbackYellow = Color(0xFFFFFF00);

TextStyle _paintedStyle(WidgetTester tester, String text) {
  final paragraph = tester.renderObject<RenderParagraph>(find.text(text));
  return paragraph.text.style!;
}

void _expectReadable(TextStyle style, {required double maxSize}) {
  expect(style.decoration ?? TextDecoration.none, TextDecoration.none);
  expect(style.decorationColor, isNot(_fallbackYellow));
  expect(style.color, isNot(_fallbackRed));
  expect(style.fontSize, lessThanOrEqualTo(maxSize));
  expect(style.fontSize, isNot(48));
}

Future<void> _pumpLogin(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: appTheme(),
      locale: const Locale('zh', 'CN'),
      home: const Login(),
    ),
  );
  await tester.pump();
}

void _expectAgreementReadable(WidgetTester tester) {
  final inherited = DefaultTextStyle.of(
    tester.element(find.text('我已阅读并同意')),
  ).style;
  expect(inherited.fontSize, isNot(48));
  expect(inherited.decoration ?? TextDecoration.none, TextDecoration.none);
  expect(inherited.color, isNot(_fallbackRed));

  _expectReadable(_paintedStyle(tester, '我已阅读并同意'), maxSize: 18);
  _expectReadable(_paintedStyle(tester, '和'), maxSize: 18);
  _expectReadable(_paintedStyle(tester, '《用户协议》'), maxSize: 18);
  _expectReadable(_paintedStyle(tester, '《隐私政策》'), maxSize: 18);
  _expectReadable(_paintedStyle(tester, '如常'), maxSize: 44);
  _expectReadable(_paintedStyle(tester, '帮一家人把看病的事，整理在一个地方。'), maxSize: 18);
}

void main() {
  testWidgets(
    'login page text uses the theme instead of the fallback error style',
    (tester) async {
      await _pumpLogin(tester);

      _expectAgreementReadable(tester);
      _expectReadable(_paintedStyle(tester, '登录'), maxSize: 20);
      _expectReadable(_paintedStyle(tester, '没有账号的手机号，验证后会自动注册。'), maxSize: 16);

      expect(find.byType(Scaffold), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('email login keeps the same agreement text style', (
    tester,
  ) async {
    await _pumpLogin(tester);
    await tester.tap(find.text('邮箱'));
    await tester.pump();

    _expectAgreementReadable(tester);
    _expectReadable(_paintedStyle(tester, '登录'), maxSize: 20);
    expect(find.text('没有账号，注册一个'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
