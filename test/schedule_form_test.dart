import 'dart:io';

import 'package:as_usual/domain.dart';
import 'package:as_usual/schedule_form.dart';
import 'package:as_usual/ui_common.dart';
import 'package:flutter/cupertino.dart'
    show
        CupertinoDatePicker,
        CupertinoPicker,
        CupertinoTextThemeData,
        CupertinoThemeData;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

const shotFont = 'ScheduleLatin';

Future<void> loadShotFont() async {
  Future<void> load(String family, String path) async {
    final bytes = await File(path).readAsBytes();
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
  }

  await load(
    'ScheduleLatin',
    '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
  );
  await load('ScheduleCJK', 'assets/fonts/NotoSansSC-Regular.ttf');
  await load(
    'MaterialIcons',
    '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
}

Future<void> tapLabel(WidgetTester tester, String text) async {
  final finder = find.text(text);
  await tester.ensureVisible(finder.first);
  await tester.tap(finder.first);
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'add-schedule form changes with the type and drops the old clutter',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      ScheduleInput? saved;
      await tester.pumpWidget(
        wrap(ScheduleEditorBody(onSave: (input) async => saved = input)),
      );
      await tester.pump();

      expect(find.text('就诊'), findsOneWidget);
      await tapLabel(tester, '检查');
      expect(find.text('这次是'), findsOneWidget);
      expect(find.text('检查'), findsOneWidget);
      expect(find.text('用药'), findsOneWidget);
      expect(find.text('治疗'), findsOneWidget);
      expect(find.text('其他'), findsOneWidget);
      expect(find.text('备注'), findsOneWidget);
      expect(find.text('按间隔重复'), findsOneWidget);
      expect(find.text('是什么事'), findsNothing);
      expect(find.text('写几个字'), findsNothing);
      expect(find.text('要带什么、要注意什么（可以不填）'), findsNothing);
      expect(find.text('这是一个疗程，要重复好几次'), findsNothing);
      expect(find.text('例如 B超复查'), findsNothing);
      expect(find.text('抽血'), findsNothing);
      expect(find.text('吃药'), findsNothing);

      await tester.tap(find.byKey(const Key('schedule_date')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(CalendarDatePicker), findsOneWidget);
      expect(find.text('确认'), findsNothing);
      expect(find.text('确定'), findsNothing);
      expect(find.text('取消'), findsNothing);
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      final targetDay = tomorrow.day == 10 ? 11 : 10;
      await tester.tap(find.text('$targetDay').last);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(CalendarDatePicker), findsNothing);
      expect(find.textContaining('$targetDay日'), findsOneWidget);

      await tester.tap(find.byKey(const Key('schedule_time')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(CupertinoDatePicker), findsOneWidget);
      expect(
        tester
            .widget<CupertinoDatePicker>(find.byType(CupertinoDatePicker))
            .use24hFormat,
        isTrue,
      );
      expect(find.text('确认'), findsNothing);
      expect(find.text('取消'), findsNothing);
      await tester.tapAt(const Offset(20, 20));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      await tester.tap(find.text('按间隔重复'));
      await tester.pump();
      expect(find.byType(CupertinoPicker), findsNWidgets(2));
      expect(find.text('间隔'), findsOneWidget);
      expect(find.text('次数'), findsOneWidget);
      await tester.ensureVisible(find.text('保存'));
      await tester.tap(find.text('保存'));
      await tester.pump();
      expect(saved, isNotNull);
      expect(saved!.type, '检查');
      expect(saved!.remark, isEmpty);
      expect(saved!.repeat, isTrue);
      expect(saved!.everyDays, 7);
      expect(saved!.count, 4);
      expect(schedulePayload(saved!)['note'], '');
      expect(schedulePayload(saved!)['title'], '检查');

      await tapLabel(tester, '用药');
      expect(find.text('同一时间的药放在一组。'), findsOneWidget);
      expect(find.text('加一种药'), findsOneWidget);
      expect(find.byKey(const Key('schedule_time')), findsNothing);
      await tester.enterText(find.byKey(const Key('schedule_med_0_0')), '氨氯地平');
      await tapLabel(tester, '加一种药');
      await tester.enterText(find.byKey(const Key('schedule_med_0_1')), '二甲双胍');
      await tapLabel(tester, '再加一个时间');
      await tester.enterText(
        find.byKey(const Key('schedule_med_1_0')),
        '阿托伐他汀',
      );
      await tester.ensureVisible(find.text('保存'));
      await tester.tap(find.text('保存'));
      await tester.pump();
      final meds = schedulePayload(saved!);
      expect(meds['type'], '用药');
      expect(meds['time'], '08:00');
      expect((meds['slots'] as List).length, 2);
      expect((meds['slots'] as List).last['time'], '20:00');
      expect(meds['title'], '氨氯地平、二甲双胍、阿托伐他汀');

      await tapLabel(tester, '治疗');
      expect(find.text('地点'), findsWidgets);
      expect(find.text('观察'), findsOneWidget);
      expect(find.text('30分钟'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('schedule_place')),
        '社区卫生服务中心',
      );
      await tester.enterText(
        find.byKey(const Key('schedule_observation')),
        '右腿有些沉',
      );
      await tester.ensureVisible(find.text('保存'));
      await tester.tap(find.text('保存'));
      await tester.pump();
      final rehab = schedulePayload(saved!);
      expect(rehab['title'], '治疗');
      expect(rehab['place'], '社区卫生服务中心');
      expect(rehab['minutes'], 30);
      expect(rehab['note'], '右腿有些沉');

      await tapLabel(tester, '其他');
      expect(find.text('存成模板'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('schedule_name')), '血液透析');
      await tester.enterText(find.byKey(const Key('schedule_place')), '肾内科');
      await tapLabel(tester, '存成模板');
      await tester.enterText(
        find.byKey(const Key('schedule_template_name')),
        '透析',
      );
      await tapLabel(tester, '保存模板');
      expect(find.text('透析'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('schedule_name')), '');
      await tapLabel(tester, '透析');
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('schedule_name')))
            .controller!
            .text,
        '血液透析',
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('schedule_place')))
            .controller!
            .text,
        '肾内科',
      );
      await tester.ensureVisible(find.text('保存'));
      await tester.tap(find.text('保存'));
      await tester.pump();
      expect(scheduleError(saved!), isNull);
      expect(schedulePayload(saved!)['title'], '血液透析');
      expect(schedulePayload(saved!)['place'], '肾内科');
    },
  );

  testWidgets('medication dose and tablet count stay optional', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    ScheduleInput? saved;
    await tester.pumpWidget(
      wrap(
        ScheduleEditorBody(
          initial: const {
            'type': '用药',
            'date': '2026-12-13',
            'time': '08:00',
            'title': '氨氯地平',
            'slots': [
              {
                'time': '08:00',
                'meds': ['氨氯地平'],
              },
            ],
          },
          editing: true,
          onSave: (input) async => saved = input,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('每片'), findsOneWidget);
    expect(find.text('片'), findsWidgets);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('schedule_dose_0_0')))
          .controller!
          .text,
      isEmpty,
    );
    await tester.enterText(find.byKey(const Key('schedule_dose_0_0')), '5mg');
    await tester.enterText(find.byKey(const Key('schedule_count_0_0')), '1');
    await tester.ensureVisible(find.text('再加一个时间'));
    await tester.tap(find.text('再加一个时间'));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('schedule_med_1_0')), '氨氯地平');
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('schedule_dose_1_0')))
          .controller!
          .text,
      '5mg',
    );
    await tester.enterText(find.byKey(const Key('schedule_count_1_0')), '1');
    await tester.ensureVisible(find.text('保存'));
    await tester.tap(find.text('保存'));
    await tester.pump();
    final data = schedulePayload(saved!);
    final slots = data['slots'] as List;
    expect(slots.first['meds'], [
      {'name': '氨氯地平', 'dose': '5mg', 'count': 1},
    ]);
    expect(slots.last['meds'], [
      {'name': '氨氯地平', 'dose': '5mg', 'count': 1},
    ]);
    expect(
      visitMedicines(
        reminders: [Record('s', 'reminder', data, 1)],
        meds: const [],
      ).single.text,
      '氨氯地平，每片 5mg，每天 2 片',
    );
  });

  testWidgets('add-schedule screenshots', (tester) async {
    Future<void> shoot(String name, Finder finder) async {
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await expectLater(
        finder,
        matchesGoldenFile('goldens/schedule-$name.png'),
      );
    }

    Future<void> show(Widget child, {Size size = const Size(390, 1600)}) async {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(wrap(child, fontFamily: shotFont));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    }

    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(loadShotFont);

    await show(
      ScheduleEditorBody(key: const ValueKey('check'), onSave: (_) async {}),
      size: const Size(390, 900),
    );
    await shoot('check', find.byKey(const Key('shot')));

    await tester.tap(find.byKey(const Key('schedule_date')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await shoot('date-picker', find.byKey(const Key('schedule_date_dialog')));
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    await tester.tap(find.text('${tomorrow.day == 10 ? 11 : 10}').last);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(CalendarDatePicker), findsNothing);

    await tester.tap(find.byKey(const Key('schedule_time')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await shoot('time-picker', find.byKey(const Key('schedule_time_sheet')));
    await tester.tapAt(const Offset(20, 20));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('按间隔重复'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await shoot('repeat', find.byKey(const Key('shot')));

    await show(
      ScheduleEditorBody(key: const ValueKey('meds'), onSave: (_) async {}),
      size: const Size(390, 1280),
    );
    await tapLabel(tester, '用药');
    await tester.enterText(find.byKey(const Key('schedule_med_0_0')), '氨氯地平');
    await tester.tap(find.text('加一种药'));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('schedule_med_0_1')), '二甲双胍');
    await tester.tap(find.text('加一种药'));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('schedule_med_0_2')), '阿司匹林');
    await tester.tap(find.text('再加一个时间'));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('schedule_med_1_0')), '阿托伐他汀');
    await tester.ensureVisible(find.text('加一种药').last);
    await tester.tap(find.text('加一种药').last);
    await tester.pump();
    await tester.enterText(find.byKey(const Key('schedule_med_1_1')), '二甲双胍');
    await tester.pump();
    await shoot('meds', find.byKey(const Key('shot')));

    await show(
      ScheduleEditorBody(key: const ValueKey('rehab'), onSave: (_) async {}),
      size: const Size(390, 1100),
    );
    await tapLabel(tester, '治疗');
    await tester.enterText(find.byKey(const Key('schedule_place')), '社区卫生服务中心');
    await tester.enterText(
      find.byKey(const Key('schedule_observation')),
      '走路后右腿有些沉，休息后缓解',
    );
    await tester.pump();
    await shoot('rehab', find.byKey(const Key('shot')));

    await show(
      ScheduleEditorBody(
        key: const ValueKey('other'),
        onSave: (_) async {},
        templates: const [
          ScheduleTemplate(
            id: '1',
            name: '透析',
            title: '血液透析',
            place: '肾内科',
            time: '07:00',
          ),
        ],
      ),
      size: const Size(390, 1100),
    );
    await tester.tap(find.text('其他'));
    await tester.pump();
    await shoot('other', find.byKey(const Key('shot')));
  }, skip: !const bool.fromEnvironment('SCHEDULE_SHOTS'));
}

Widget wrap(Widget child, {String? fontFamily}) {
  final base = ThemeData(
    useMaterial3: true,
    fontFamily: fontFamily,
    fontFamilyFallback: fontFamily == null ? null : const ['ScheduleCJK'],
    colorScheme: ColorScheme.fromSeed(
      seedColor: teal,
      primary: teal,
      surface: pageBg,
    ),
  );
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: base.copyWith(
      scaffoldBackgroundColor: pageBg,
      cupertinoOverrideTheme: fontFamily == null
          ? null
          : CupertinoThemeData(
              textTheme: CupertinoTextThemeData(
                textStyle: TextStyle(
                  fontFamily: fontFamily,
                  fontFamilyFallback: const ['ScheduleCJK'],
                  color: ink,
                ),
                pickerTextStyle: TextStyle(
                  fontFamily: fontFamily,
                  fontFamilyFallback: const ['ScheduleCJK'],
                  fontSize: 20,
                  color: ink,
                ),
                dateTimePickerTextStyle: TextStyle(
                  fontFamily: fontFamily,
                  fontFamilyFallback: const ['ScheduleCJK'],
                  fontSize: 21,
                  color: ink,
                ),
              ),
            ),
      textTheme: base.textTheme.apply(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFamily == null ? null : const ['ScheduleCJK'],
        bodyColor: ink,
        displayColor: ink,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: pageBg,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: line, width: 1.5),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: line, width: 1.5),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: teal, width: 2),
        ),
      ),
    ),
    home: RepaintBoundary(
      key: const Key('shot'),
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(child: child),
      ),
    ),
  );
}
