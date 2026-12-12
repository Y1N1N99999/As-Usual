import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:as_usual/domain.dart';
import 'package:as_usual/first_report.dart';
import 'package:as_usual/pro.dart';
import 'package:as_usual/today.dart';

void main() {
  testWidgets('empty shelf names the selected person and keeps the schedule link', (tester) async {
    var shot = 0, scheduled = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FirstReportHero(
          self: false,
          name: '妈妈',
          onShoot: () => shot++,
          onSchedule: () => scheduled++,
        ),
      ),
    ));

    expect(find.textContaining('给妈妈拍一张报告'), findsOneWidget);
    expect(find.textContaining('我帮你认出来、整理好'), findsOneWidget);
    expect(find.text('给妈妈拍第一份报告'), findsOneWidget);
    expect(find.text(firstReportScheduleLink), findsOneWidget);
    expect(find.textContaining('替妈妈'), findsNothing);
    expect(find.textContaining('家庭版'), findsNothing);

    await tester.tap(find.text('给妈妈拍第一份报告'));
    await tester.tap(find.text(firstReportScheduleLink));
    expect(shot, 1);
    expect(scheduled, 1);
  });

  testWidgets('self empty shelf uses the first-person wording', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: FirstReportHero(self: true, name: '我', onShoot: _noop, onSchedule: _noop)),
    ));
    expect(find.textContaining('先拍一张报告'), findsOneWidget);
    expect(find.text('拍第一份报告'), findsOneWidget);
    expect(find.text(firstReportSubtitle), findsOneWidget);
  });

  testWidgets('latest report card offers a follow-up and the saved report', (tester) async {
    var scheduled = 0, opened = 0;
    const data = {'date': '2026-11-30', 'category': '血常规'};
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LatestReportHero(
          title: latestReportTitle(data),
          body: latestReportBody(data),
          onSchedule: () => scheduled++,
          onOpen: () => opened++,
        ),
      ),
    ));
    expect(find.text('最近一份报告'), findsOneWidget);
    expect(find.text('11月30日 血常规'), findsOneWidget);
    expect(find.text('已存好。下次再拍一份血常规，就能和这次比。'), findsOneWidget);
    await tester.tap(find.text('记下复查时间'));
    await tester.tap(find.text('看这份报告'));
    expect(scheduled, 1);
    expect(opened, 1);
  });

  testWidgets('first saved sheet uses real recognition and drops unknown pieces', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FirstReportSavedSheet(
          data: {
            'date': '2026-11-30',
            'category': '血常规',
            'items': List.generate(22, (_) => {'name': '白细胞'}),
          },
          onShoot: () {},
          onSchedule: () {},
          onPack: () async {},
          onPacked: () {},
          onLater: () {},
        ),
      ),
    ));
    expect(find.text('第一份报告存好了'), findsOneWidget);
    expect(find.text('认出来是'), findsOneWidget);
    expect(find.text('11月30日，血常规'), findsOneWidget);
    expect(find.text('识别出 22 项结果'), findsOneWidget);
    expect(find.text('再拍一份以前的血常规'), findsOneWidget);
    expect(find.text('记下下次复查的时间'), findsOneWidget);
    expect(find.text('放进就诊包'), findsOneWidget);
    expect(find.text('先这样'), findsOneWidget);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FirstReportSavedSheet(
          data: const <String, dynamic>{},
          onShoot: _noop,
          onSchedule: _noop,
          onPack: _noopAsync,
          onPacked: _noop,
          onLater: _noop,
        ),
      ),
    ));
    expect(find.text('认出来是'), findsNothing);
    expect(find.textContaining('识别出'), findsNothing);
    expect(find.text('再拍一份以前的报告'), findsOneWidget);
  });

  testWidgets('putting the report in the visit bag reports a failure without closing', (tester) async {
    var packed = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FirstReportSavedSheet(
          data: const {'category': '血常规'},
          onShoot: () {},
          onSchedule: () {},
          onPack: () async => throw StateError('还没找到这份报告'),
          onPacked: () => packed++,
          onLater: () {},
        ),
      ),
    ));
    await tester.tap(find.text('放进就诊包'));
    await tester.pump();
    expect(packed, 0);
    expect(find.text('还没找到这份报告'), findsOneWidget);
    expect(find.text('第一份报告存好了'), findsOneWidget);
  });

  testWidgets('gift card is filled in before payment', (tester) async {
    String? paid;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: GiftCardSheet(
          wechatEnabled: false,
          onPay: (to, message, provider) async {
            paid = '$provider|$to|$message';
          },
        ),
      ),
    ));
    expect(find.text('送给谁'), findsOneWidget);
    expect(find.text('这份心意送给你'), findsOneWidget);
    expect(find.text('早日康复，有我在。'), findsWidgets);
    expect(find.text('如常家庭版，一年'), findsOneWidget);
    expect(find.textContaining('人已领取'), findsNothing);
    expect(find.textContaining('敬赠'), findsNothing);
    expect(find.textContaining('谨以此'), findsNothing);
    await tester.enterText(find.byType(TextField).first, '王阿姨');
    await tester.pump();
    expect(find.text('这份心意送给你'), findsOneWidget);
    expect(find.text('王阿姨，这份心意送给你'), findsNothing);
    expect(find.text('送给王阿姨'), findsNothing);
    await tester.tap(find.text('支付宝 ¥98'));
    await tester.pump();
    expect(paid, 'alipay|王阿姨|早日康复，有我在。');
    expect(find.text('微信 ¥98'), findsOneWidget);
  });

  testWidgets('later reports offer the next visit as the default step', (tester) async {
    var scheduled = 0, later = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NextCheckSheet(onSchedule: () => scheduled++, onLater: () => later++),
      ),
    ));
    expect(find.text('报告存好了'), findsOneWidget);
    expect(find.text('记下下次复查的时间'), findsOneWidget);
    await tester.tap(find.text('记下下次复查的时间'));
    await tester.tap(find.text('先这样'));
    expect(scheduled, 1);
    expect(later, 1);
  });
}

void _noop() {}
Future<void> _noopAsync() async {}
