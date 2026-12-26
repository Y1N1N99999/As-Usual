import 'package:flutter_test/flutter_test.dart';
import 'package:as_usual/domain.dart';
import 'package:as_usual/recognize_batch.dart';

Record rec(String kind, Map<String, dynamic> data, [String id = 'x']) =>
    Record(id, kind, data, 1);
String rel(int days) => day(DateTime.now().add(Duration(days: days)));

void main() {
  test('batch dates cross month safely', () {
    expect(batchDates(DateTime(2026, 1, 31), 21, 3).map(day).toList(), [
      '2026-01-31',
      '2026-02-21',
      '2026-03-14',
    ]);
    expect(() => batchDates(DateTime.now(), 0, 3), throwsArgumentError);
  });

  test('qualified and textual values never become chart numbers', () {
    expect(numeric('<0.1'), isNull);
    expect(numeric('阴性'), isNull);
    expect(numeric('0'), 0);
  });

  test('flags come only from the report itself', () {
    expect(abnormal({'value': '4', 'low': '5', 'high': '10'}), '');
    expect(abnormal({'value': '4'}), '');
    expect(abnormal({'value': '108', 'reference': '115-150'}), '');
    expect(abnormal({'value': '<0.1', 'reference': '<5', 'high': '5'}), '');
    expect(parseReference('阴性'), (null, null));
    expect(itemFlag({'value': '±'}), '');
    expect(itemFlag({'value': '阴性'}), '');
    expect(itemFlag({'value': '12.2', 'flag': '↑'}), '↑');
    expect(
      itemFlag({'value': '5', 'low': '3', 'high': '10', 'flag': '↑'}),
      '↑',
    );
    expect(itemFlag({'value': '12.5↑'}), '↑');
    expect(sourcePrintedMark({'value': '108', 'flag': '偏高'}), '偏高');
    expect(
      itemOpensComparison({'value': '108', 'low': '115', 'high': '150'}),
      isTrue,
    );
    expect(
      itemOpensComparison({'value': '4.4', 'low': '3.5', 'high': '9.5'}),
      isTrue,
    );
    expect(
      itemOpensComparison({'name': '红细胞压积', 'value': '32', 'flag': '↓'}),
      isTrue,
    );
  });

  test(
    'different names for the same indicator are matched, units are not converted',
    () {
      expect(canonicalId('白细胞计数（WBC）'), 'wbc');
      expect(canonicalId('*促甲状腺激素(TSH)'), 'tsh');
      expect(canonicalId('甲状腺球蛋白(Tg)'), isNull);
      expect(canonicalId('CA 15-3'), 'ca153');
      expect(canonicalId('某个新指标'), isNull);
      expect(
        metricKey({'name': 'WBC', 'unit': '10^9/L'}),
        metricKey({'name': '白细胞计数', 'unit': '×10⁹/L'}),
      );
      expect(
        metricKey({'name': 'HGB', 'unit': 'g/L'}),
        isNot(metricKey({'name': 'HGB', 'unit': 'g/dL'})),
      );
    },
  );

  test('plain summary restates results without interpreting them', () {
    final ok = rec('doc', {
      'category': '血常规',
      'items': [
        {'name': '白细胞', 'value': '4.4', 'low': '3.5', 'high': '9.5'},
      ],
    });
    expect(plainSummary(ok).first, contains('白细胞 4.4'));
    expect(plainSummary(ok).first, contains('参考'));
    expect(plainSummary(ok).join(), isNot(contains('都在报告写的参考范围内')));
    final low = rec('doc', {
      'category': '血常规',
      'items': [
        {'name': '血红蛋白', 'value': '114', 'low': '115', 'high': '150'},
      ],
    });
    expect(plainSummary(low).first, contains('血红蛋白 114'));
    expect(plainSummary(low).first, contains('参考'));
    expect(plainSummary(low).join(), isNot(contains('低于参考范围')));
    expect(plainSummary(low).join(), isNot(contains('偏高')));
    expect(plainSummary(low).join(), isNot(contains('偏低')));
  });

  test('speaks times the way people say them', () {
    expect(clockText('09:00'), '09:00');
    expect(clockText('14:30'), '14:30');
    expect(clockText(''), '');
    expect(daysText(0), '今天');
    expect(daysText(5), '5 天后');
  });

  test(
    'today card prefers a visit within 48 hours, then an empty report shelf',
    () {
      final now = DateTime.now();
      final soon = rec('reminder', {
        'date': rel(0),
        'time': '09:00',
        'title': '复查',
      });
      final far = rec('reminder', {
        'date': rel(5),
        'time': '09:00',
        'title': '复查',
      });
      final past = rec('reminder', {
        'date': rel(-2),
        'time': '09:00',
        'title': '复查',
      });
      final done = rec('reminder', {
        'date': rel(0),
        'time': '09:00',
        'done': true,
      });
      final doc = rec('doc', {'category': '血常规', 'date': '2026-11-30'});
      final outside = now.add(const Duration(hours: 49));
      final hh = outside.hour.toString().padLeft(2, '0');
      final mm = outside.minute.toString().padLeft(2, '0');
      final beyond = rec('reminder', {
        'date': day(outside),
        'time': '$hh:$mm',
        'title': '复查',
      });

      expect(reminderWithin48Hours(soon, now), isTrue);
      expect(reminderWithin48Hours(beyond, now), isFalse);
      expect(reminderWithin48Hours(past, now), isFalse);
      expect(reminderWithin48Hours(done, now), isFalse);
      expect(
        todayCardFor(reminders: [soon], docs: const [], now: now),
        TodayCard.nextUp,
      );
      expect(
        todayCardFor(reminders: [soon], docs: [doc], now: now),
        TodayCard.nextUp,
      );
      expect(
        todayCardFor(reminders: [far], docs: const [], now: now),
        TodayCard.firstReport,
      );
      expect(
        todayCardFor(reminders: const [], docs: const [], now: now),
        TodayCard.firstReport,
      );
      expect(
        todayCardFor(reminders: [done, past], docs: const [], now: now),
        TodayCard.firstReport,
      );
      expect(
        todayCardFor(reminders: const [], docs: [doc], now: now),
        TodayCard.latestReport,
      );
      expect(
        todayCardFor(reminders: [far], docs: [doc], now: now),
        TodayCard.unchanged,
      );
      expect(
        todayCardFor(reminders: [past], docs: [doc], now: now),
        TodayCard.unchanged,
      );
    },
  );

  test(
    'first report copy follows the selected person and omits unknown recognition',
    () {
      expect(firstReportTitle(self: true, name: '我'), '先拍一张报告');
      expect(firstReportButton(self: true, name: '我'), '拍第一份报告');
      expect(firstReportTitle(self: false, name: '妈妈'), '给妈妈拍一张报告');
      expect(firstReportButton(self: false, name: '妈妈'), '给妈妈拍第一份报告');
      expect(firstReportTitle(self: false, name: '爸爸'), '给爸爸拍一张报告');
      expect(firstReportButton(self: false, name: '  '), '给家人拍第一份报告');

      final full = {
        'date': '2026-11-30',
        'category': '血常规',
        'items': List.generate(22, (_) => {'name': '白细胞'}),
      };
      expect(recognizedHeadline(full), '11月30日，血常规');
      expect(recognizedItemCount(full), 22);
      expect(shootEarlierTitle(full), '再拍一份以前的血常规');
      expect(latestReportTitle(full), '11月30日 血常规');
      expect(latestReportBody(full), '已存好。下次再拍一份血常规，就能和这次比。');

      expect(recognizedHeadline({'category': '出院小结'}), '出院小结');
      expect(recognizedHeadline({'date': '2026-11-30'}), '11月30日');
      expect(recognizedHeadline({}), isNull);
      expect(recognizedHeadline({'date': '不是日期', 'category': ''}), isNull);
      expect(recognizedItemCount({}), isNull);
      expect(recognizedItemCount({'items': []}), isNull);
      expect(shootEarlierTitle({}), '再拍一份以前的报告');
      expect(latestReportTitle({}), '报告');
      expect(latestReportBody({}), '已存好。下次再拍一份报告，就能和这次比。');
      expect(latestReportBody({'category': '肝肾功能'}), '已存好。下次再拍一份肝肾功能，就能和这次比。');
    },
  );

  test('clinic visits get a prep reminder 3 days and 1 day before', () {
    final now = DateTime(2026, 12, 10, 15);
    final visit = rec('reminder', {
      'date': '2026-12-20',
      'time': '09:30',
      'type': '复查',
      'title': '血常规复查',
    }, 'v');
    final meds = rec('reminder', {
      'date': '2026-12-12',
      'time': '08:00',
      'type': '吃药',
      'title': '吃药',
    }, 'm');
    final soon = rec('reminder', {
      'date': '2026-12-11',
      'time': '10:00',
      'type': '复查',
      'title': '门诊',
    }, 's');
    final notices = localNotices([visit, meds, soon], now);
    final prep = notices.where((n) => n.payload.startsWith('prep:')).toList();
    expect(prep.map((n) => '${n.payload}@${n.when.month}-${n.when.day}'), [
      'prep:s@12-11',
      'prep:v@12-17',
      'prep:v@12-19',
      'prep:v@12-20',
    ]);
    expect(prep.every((n) => n.title == '如常 · 就诊准备'), isTrue);
    expect(prep.every((n) => n.body.contains('就诊包')), isTrue);
    expect(
      prep.every(
        (n) =>
            !n.body.contains('准备清单') &&
            !n.body.contains('血常规') &&
            !n.body.contains('门诊'),
      ),
      isTrue,
    );
    expect(notices.where((n) => n.payload == 'm').length, 1);
    expect(notices.where((n) => n.payload == 'v'), isEmpty);
    expect(
      prep.where((n) => n.payload == 'prep:v').last.when,
      DateTime(2026, 12, 20, 9, 30),
    );
    expect(
      uploadSpaceBlock(
        incomingBytes: 100,
        usedBytes: 0,
        limitBytes: 1000,
        phoneFreeBytes: 5000,
      ),
      isNull,
    );
    final cloud = uploadSpaceBlock(
      incomingBytes: 30 * 1024 * 1024,
      usedBytes: 1024 * 1024 * 1024 - 10 * 1024 * 1024,
      limitBytes: 1024 * 1024 * 1024,
    );
    expect(cloud, contains('还剩'));
    expect(cloud, contains('删掉不需要的原件'));
    final phone = uploadSpaceBlock(
      incomingBytes: 8 * 1024 * 1024,
      usedBytes: 0,
      limitBytes: 1024 * 1024 * 1024,
      phoneFreeBytes: 2 * 1024 * 1024,
    );
    expect(phone, contains('手机'));
    final big = uploadSpaceBlock(
      incomingBytes: 21 * 1024 * 1024,
      usedBytes: 0,
      limitBytes: 1024 * 1024 * 1024,
      largestFileBytes: 21 * 1024 * 1024,
    );
    expect(big, contains('20'));
    expect(yearlySavingsYuan, 46);
    expect(yearlySavingsLine(), '比按月付一年省 ¥46');
    expect(giftCardDedication('沐宝'), '这份心意送给你');
    expect(giftCardDedication('  '), '这份心意送给你');
    expect(giftCardDedication('王阿姨'), '这份心意送给你');
    expect(giftCardDedication('沐宝'), isNot(contains('沐宝')));
    expect(giftCardDedication('沐宝'), isNot(contains('敬赠')));
    expect(giftCardDedication('沐宝'), isNot(contains('谨以此')));
    expect(
      giftCardShareText(to: '王阿姨', message: '早日康复，有我在。', code: 'AB12'),
      '这份心意送给你\n早日康复，有我在。\n如常家庭版，一年。下载 App 后，在“设置 → 家庭版 → 兑换码”里输入：AB12',
    );
    expect(
      giftCardShareText(to: '沐宝', message: '如鱼得水', code: 'AB12'),
      '这份心意送给你\n如鱼得水\n如常家庭版，一年。下载 App 后，在“设置 → 家庭版 → 兑换码”里输入：AB12',
    );
    expect(
      giftCardShareText(to: '沐宝', message: '如鱼得水', code: 'AB12'),
      isNot(contains('沐宝')),
    );
    expect(
      giftCardShareText(to: '  ', message: '', code: 'X'),
      '这份心意送给你\n如常家庭版，一年。下载 App 后，在“设置 → 家庭版 → 兑换码”里输入：X',
    );
  });

  test('upcoming and overdue split by today', () {
    final rs = [
      rec('reminder', {'date': rel(3), 'time': '09:00', 'title': 'A'}, 'a'),
      rec('reminder', {'date': rel(-2), 'time': '09:00', 'title': 'B'}, 'b'),
      rec('reminder', {
        'date': rel(1),
        'time': '09:00',
        'title': 'C',
        'done': true,
      }, 'c'),
    ];
    expect(upcoming(rs).map((r) => r.id), ['a']);
    expect(overdue(rs).map((r) => r.id), ['b']);
  });

  test('visit todos match existing reminders by date and keyword', () {
    final rs = [
      rec('reminder', {'date': rel(7), 'title': '复查血常规'}, 'r1'),
    ];
    expect(findReminder({'date': rel(7), 'key': '血常规'}, rs)?.id, 'r1');
    expect(findReminder({'date': rel(8), 'key': '血常规'}, rs), isNull);
    expect(findReminder({'reminder_id': 'r1'}, rs)?.id, 'r1');
  });

  test(
    'courses group by name and do not count past unconfirmed dates as done',
    () {
      final g = courseGroups([
        rec('reminder', {'course': '透析', 'date': rel(-3)}, 'a'),
        rec('reminder', {'course': '透析', 'date': rel(4)}, 'b'),
        rec('reminder', {'date': rel(1)}, 'c'),
      ]);
      expect(g.keys, ['透析']);
      expect(g['透析']!.where(courseDone).length, 0);
      expect(g['透析']!.where(coursePending).length, 1);
    },
  );

  test('invoice summary shows the total', () {
    final r = rec('doc', {
      'category': '费用票据',
      'items': [
        {'name': '西药费', 'value': '100.00'},
        {'name': '合计', 'value': '100.00'},
      ],
    });
    expect(plainSummary(r).first, contains('合计 100.00 元'));
  });

  test('doctor summary lists what the patient wrote, newest first', () {
    final lines = doctorSummary(
      reminders: [
        rec('reminder', {
          'type': '治疗',
          'course': '康复理疗',
          'date': rel(-10),
        }, 'c1'),
        rec('reminder', {
          'type': '治疗',
          'course': '康复理疗',
          'date': rel(11),
        }, 'c2'),
      ],
      docs: [
        rec('doc', {
          'category': '血常规',
          'date': rel(-2),
          'items': [
            {'name': '血红蛋白', 'value': '114', 'low': '115', 'high': '150'},
          ],
        }),
      ],
      notes: [
        rec('note', {
          'date': rel(-3),
          'time': '10:00',
          'text': '早一点',
          'temp': 36.8,
        }, 'n1'),
        rec('note', {'date': rel(-1), 'time': '10:00', 'text': '晚一点'}, 'n2'),
      ],
      meds: [
        rec('med', {'text': '止吐药'}),
      ],
      questions: [
        rec('question', {'text': '能洗头吗', 'done': false}),
      ],
    );
    final m = Map.fromEntries(lines);
    expect(m['康复理疗'], contains('已做 0 次'));
    expect(m['康复理疗'], contains('待确认 1 次'));
    expect(m['最近化验'], contains('血红蛋白 114'));
    expect(m['最近化验'], contains('参考'));
    expect(m['最近化验'], isNot(contains('↓')));
    expect(m['最近化验'], isNot(contains('均在参考范围内')));
    expect(m['最近记下的']!.split('\n').first, contains('晚一点'));
    expect(m['最高体温'], contains('36.8'));
    expect(m['想问的'], '能洗头吗');
  });

  test('report titles use the exam name instead of a hospital form', () {
    const slip = '四川大学华西医院实验医学科临检与血液检验报告单';
    expect(isFormTitle(slip), isTrue);
    expect(isFormTitle('血常规'), isFalse);
    expect(isFormTitle('胸部CT'), isFalse);
    expect(isFormTitle('妈妈的血常规'), isFalse);
    expect(hospitalInTitle(slip), '四川大学华西医院');
    final saved = {
      'title': slip,
      'category': '血常规',
      'hospital': '四川大学华西医院',
      'items': [
        {'name': '*红细胞计数(RBC)', 'value': '4.82'},
        {'name': '*血红蛋白(HGB)', 'value': '141'},
      ],
    };
    expect(reportTitle(saved), '血常规');
    expect(reportHospital(saved), '四川大学华西医院');
    expect(reportTitle({'title': '妈妈的血常规', 'category': '血常规'}), '妈妈的血常规');
    expect(
      reportTitle({
        'title': '四川大学华西医院放射科CT检查报告单',
        'category': '影像',
        'modality': 'CT',
        'site': '胸部',
      }),
      '胸部CT',
    );
    expect(
      reportTitle({
        'title': slip,
        'category': '其他',
        'items': [
          {'name': '白细胞计数', 'value': '4.84'},
          {'name': '血红蛋白', 'value': '141'},
        ],
      }),
      '血常规',
    );
    final draft = <String, dynamic>{
      'title': slip,
      'category': '血常规',
      'hospital': '',
    };
    normalizeRecognizedReport(draft);
    expect(draft['title'], '血常规');
    expect(draft['hospital'], '四川大学华西医院');
    expect(draft['support'], 'item_list');
  });

  test(
    'only item-list labs keep rows; other reports drop guessed structure',
    () {
      final blood = {
        'category': '血常规',
        'title': '血常规',
        'findings': '不该留下的所见',
        'modality': 'CT',
        'items': [
          {'name': '白细胞', 'value': '4.4', 'low': '3.5', 'high': '9.5'},
          {'name': '血红蛋白', 'value': '108', 'reference': '115-150'},
          {'name': '红细胞压积', 'value': '32.1', 'flag': '↓'},
        ],
      };
      normalizeRecognizedReport(blood);
      expect(blood['support'], 'item_list');
      expect(blood['category'], '血常规');
      expect((blood['items'] as List).length, 3);
      expect(blood['findings'], '');
      expect(blood['modality'], '');

      final urine = {
        'category': '尿常规',
        'findings': '未见异常',
        'items': [
          {'name': '尿蛋白', 'value': '阴性'},
          {'name': '酮体', 'value': '+'},
        ],
      };
      normalizeRecognizedReport(urine);
      expect(urine['support'], 'item_list');
      expect((urine['items'] as List).length, 2);
      expect(urine['findings'], '');

      final imaging = {
        'category': '影像',
        'title': '四川大学华西医院放射科CT检查报告单',
        'modality': 'CT',
        'site': '胸部',
        'findings': '右肺上叶结节',
        'follow_up': '3个月后',
        'items': [
          {'name': '备注', 'value': '无'},
        ],
        'lesions': [
          {'location': '右肺上叶', 'size1': '8'},
        ],
      };
      normalizeRecognizedReport(imaging);
      expect(imaging['support'], 'unsupported');
      expect(imaging['items'], isEmpty);
      expect(imaging['findings'], '');
      expect(imaging['lesions'], isEmpty);
      expect(imaging['modality'], '');
      expect(imaging['title'], '胸部CT');
      expect(imaging['hospital'], '四川大学华西医院');
      expect(imaging['category'], '其他');
      expect(recognizedDetailLines(imaging), isEmpty);
      expect(recognizedHeadline(imaging), isNull);
      expect(
        unsupportedReportExplanation(imaging),
        '胸部CT报告我们本着可靠的原则不识别内容，整体作为文档保存，需要时可随时调阅',
      );
      expect(unsupportedReportKinds, '能逐项识别的是便于对比且有确切指标的检测项');

      final named = {
        'category': '影像',
        'title': '头颅CT平扫',
        'findings': '左侧基底节区低密度',
        'lesions': [
          {'location': '左侧基底节', 'size1': '12'},
        ],
      };
      normalizeRecognizedReport(named);
      expect(named['support'], 'unsupported');
      expect(named['title'], '头颅CT平扫');
      expect(named['findings'], '');
      expect(named['lesions'], isEmpty);
      expect(named['items'], isEmpty);
      expect(
        unsupportedReportExplanation(named),
        '头颅CT平扫报告我们本着可靠的原则不识别内容，整体作为文档保存，需要时可随时调阅',
      );

      final already = <String, dynamic>{
        'category': '影像',
        'title': '胸部CT报告',
        'findings': '双肺纹理增多',
      };
      normalizeRecognizedReport(already);
      expect(already['title'], '胸部CT报告');
      expect(already['findings'], '');
      expect(unsupportedReportLead('胸部CT报告'), '胸部CT报告');
      expect(unsupportedReportExplanation(already), contains('胸部CT报告我们本着'));
      expect(unsupportedReportExplanation(already), isNot(contains('报告报告')));

      final unnamed = <String, dynamic>{
        'category': '影像',
        'modality': 'CT',
        'site': '胸部',
        'findings': '右肺结节',
      };
      normalizeRecognizedReport(unnamed);
      expect(unnamed['title'], '报告');
      expect(unnamed['findings'], '');
      expect(unnamed['modality'], '');
      expect(
        unsupportedReportExplanation(unnamed),
        '这份报告我们本着可靠的原则不识别内容，整体作为文档保存，需要时可随时调阅',
      );

      final bill = {
        'category': '费用票据',
        'items': [
          {'name': '合计', 'value': '320'},
        ],
      };
      normalizeRecognizedReport(bill);
      expect(bill['support'], 'unsupported');
      expect(bill['items'], isEmpty);
    },
  );

  test('compare title stays natural when every result is in range', () {
    expect(comparePageTitle(segment: 1, abnormalCount: 0), '血检对比');
    expect(comparePageTitle(segment: 0, abnormalCount: 0), '血检对比');
    expect(comparePageTitle(segment: 0, abnormalCount: 3), '血检对比');
    expect(comparePageTitle(segment: 2, abnormalCount: 3), '影像对比');
    expect(nextVisitPrompt, '下次就诊是哪一天');
    expect(nextVisitMissing, '还没写下次就诊是哪一天');
  });

  test('old notes with marks still open and do not invent medicine', () {
    const line = '他说说什么嘛？说什么嘛？待会儿11点钟我就走了可以吗？';
    final stored = {
      'title': '门诊咨询',
      'lines': [
        {'speaker': '0', 'start': 0, 'who': '其他', 'text': line},
      ],
      'marks': [0, '坏标记'],
      'sum': {
        'judge': [],
        'meds': [],
        'care': [],
        'highlights': [line],
      },
    };
    final casual = briefOf(stored);
    expect(casual.title, visitEmptyGist);
    expect(casual.title, isNot(contains(visitDialogueTitle)));
    expect(casual.title, isNot(contains('诊断')));
    expect(casual.judge, isEmpty);
    expect(casual.doctorQuotes, isEmpty);
    expect(casual.gap, contains('没有医生在说明病情'));
    expect(casual.gap, isNot(contains('血常规')));
    expect(casual.gap, isNot(contains('这句重要')));

    final doctor = briefVisit(
      title: '呼吸内科复诊',
      lines: [
        {'speaker': '0', 'start': 1, 'who': '医生', 'text': '血常规比上次好。'},
        {'speaker': '1', 'start': 8, 'who': '自己', 'text': '那药还吃吗？'},
        {'speaker': '0', 'start': 12, 'who': '医生', 'text': '这个药继续吃，两周后来复查。'},
      ],
      sum: {
        'judge': ['血常规比上次好'],
        'meds': ['这个药继续吃'],
        'care': [],
      },
      hasTodos: true,
    );
    expect(doctor.title, '呼吸内科复诊');
    expect(doctor.judge, ['血常规比上次好']);
    expect(doctor.meds, ['这个药继续吃']);
    expect(doctor.doctorQuotes, isEmpty);
    expect(doctor.gap, '这次没有提到要注意的事。');

    final quotes = briefVisit(
      title: '呼吸内科复诊',
      lines: [
        {'speaker': '0', 'start': 4, 'who': '医生', 'text': '血常规比上次好。'},
      ],
      sum: const {},
      hasTodos: false,
    );
    expect(quotes.doctorQuotes.single.text, '血常规比上次好。');
    expect(quotes.gap, contains('医生的原话'));
    expect(quotes.title, '呼吸内科复诊');

    final dated = Map<String, dynamic>.from(stored);
    dated['date'] = '2026-12-11';
    dated['title'] = visitDialogueTitle;
    final shown = briefOf(dated);
    expect(shown.title, '12月11日 $visitEmptyGist');
    expect(shown.title, isNot(contains('血常规')));
    expect(shown.gap, contains('没有医生在说明病情'));

    final discussed = briefVisit(
      title: visitDialogueTitle,
      date: '2026-12-11',
      lines: const [],
      sum: {
        'judge': ['血常规比上次好'],
        'meds': ['这个药继续吃'],
        'care': [],
      },
      hasTodos: false,
      todoTexts: const ['两周后来复查'],
    );
    expect(discussed.title, '12月11日 血常规比上次好，这个药继续吃，两周后来复查');
    expect(discussed.title, isNot(contains(visitDialogueTitle)));
  });

  test('appointments, treatments and investigations stay distinct', () {
    expect(scheduleTypes, ['就诊','检查','治疗','用药','其他']);
    expect(scheduleTypeOf('复查'), '就诊');
    expect(scheduleTypeOf('抽血'), '检查');
    expect(scheduleTypeOf('吃药'), '用药');
    expect(scheduleTypeOf('治疗'), '治疗');
    expect(scheduleTypeOf('入院'), '其他');
    expect(reminderTypes, contains('复查'));
    expect(durationLabel(45), '45分钟');
    expect(durationLabel(60), '1小时');
    expect(durationLabel(90), '1小时30分钟');
  });

  test(
    '检查 keeps the 3-day and 1-day 9:00 reminders, old blood draws do not',
    () {
      final now = DateTime(2026, 12, 10, 8);
      final check = rec('reminder', {
        'date': '2026-12-20',
        'time': '09:30',
        'type': '检查',
        'title': '血常规',
      }, 'c');
      final draw = rec('reminder', {
        'date': '2026-12-20',
        'time': '08:00',
        'type': '抽血',
        'title': '抽血',
      }, 'b');
      final notices = localNotices([check, draw], now);
      expect(notices.where((n) => n.payload == 'prep:c').map((n) => n.when), [
        DateTime(2026, 12, 17, 9),
        DateTime(2026, 12, 19, 9),
        DateTime(2026, 12, 20, 9, 30),
      ]);
      expect(notices.where((n) => n.payload.startsWith('prep:b')), isEmpty);
      expect(
        notices.where((n) => n.payload == 'b').single.when,
        DateTime(2026, 12, 20, 8),
      );
      expect(
        notices
            .where((n) => n.payload == 'prep:c')
            .every((n) => n.when.hour == 9 || n.payload == 'prep:c'),
        isTrue,
      );
      expect(
        notices.where((n) => n.when == DateTime(2026, 12, 17, 9)).single.body,
        contains('3 天'),
      );
    },
  );

  test(
    'medication slots ring at each time and stay off the clinic reminder',
    () {
      final meds = rec('reminder', {
        'date': '2026-12-12',
        'time': '07:30',
        'type': '用药',
        'title': '氨氯地平、二甲双胍等',
        'slots': [
          {
            'time': '20:00',
            'meds': ['阿托伐他汀', '二甲双胍'],
          },
          {
            'time': '07:30',
            'meds': ['氨氯地平', ' 二甲双胍 ', ''],
          },
        ],
      }, 'm');
      final morning = localNotices([meds], DateTime(2026, 12, 10, 8));
      expect(morning.map((n) => n.when), [
        DateTime(2026, 12, 12, 7, 30),
        DateTime(2026, 12, 12, 20),
      ]);
      expect(
        morning.every((n) => n.payload == 'm' && !n.body.contains('氨氯地平')),
        isTrue,
      );
      final afternoon = localNotices([meds], DateTime(2026, 12, 12, 12));
      expect(afternoon.map((n) => n.when), [DateTime(2026, 12, 12, 20)]);
      expect(
        nextVisit([
          meds,
          rec('reminder', {
            'date': rel(4),
            'time': '09:00',
            'type': '就诊',
            'title': '门诊',
          }, 'c'),
        ])?.id,
        'c',
      );
    },
  );

  test(
    'schedule payload follows the type and repeat copies share a course',
    () {
      final meds = schedulePayload(
        const ScheduleInput(
          type: '用药',
          date: '2026-12-13',
          remark: '晚饭后',
          slots: [
            MedSlot('20:00', [MedDose('阿托伐他汀'), MedDose('二甲双胍')]),
            MedSlot('07:30', [
              MedDose('氨氯地平'),
              MedDose('二甲双胍'),
              MedDose('阿司匹林'),
            ]),
          ],
        ),
      );
      expect(meds['type'], '用药');
      expect(meds['time'], '07:30');
      expect(meds['title'], '氨氯地平、二甲双胍等');
      expect(meds['note'], '晚饭后');
      expect((meds['slots'] as List).first['meds'], ['氨氯地平', '二甲双胍', '阿司匹林']);
      expect(
        scheduleError(const ScheduleInput(type: '用药', date: '2026-12-13')),
        '请写上药名',
      );

      final check = schedulePayload(
        const ScheduleInput(type: '检查', date: '2026-12-20', time: '9:05'),
      );
      expect(check['title'], '检查');
      expect(check['note'], '');
      expect(check['time'], '09:05');
      expect(check.containsKey('slots'), isFalse);
      expect(
        schedulePayload(
          const ScheduleInput(type: '检查', date: '2026-12-20', remark: '血常规'),
        )['title'],
        '血常规',
      );

      final rehab = schedulePayload(
        const ScheduleInput(
          type: '治疗',
          date: '2026-12-13',
          time: '15:00',
          place: '社区卫生服务中心',
          minutes: 45,
          observation: '右腿有些沉',
        ),
      );
      expect(rehab['title'], '治疗');
      expect(rehab['place'], '社区卫生服务中心');
      expect(rehab['minutes'], 45);
      expect(rehab['note'], '右腿有些沉');

      expect(
        scheduleError(const ScheduleInput(type: '其他', date: '2026-12-13')),
        '请写上名称',
      );
      expect(
        scheduleError(const ScheduleInput(type: '检查', date: '2026-12-13')),
        isNull,
      );

      final copies = scheduleCopies(
        const ScheduleInput(
          type: '治疗',
          date: '2026-01-31',
          place: '康复科',
          repeat: true,
          everyDays: 1,
          count: 3,
          minutes: 30,
        ),
      );
      expect(copies.map((item) => item['date']), [
        '2026-01-31',
        '2026-02-01',
        '2026-02-02',
      ]);
      expect(copies.first['course'], '康复科');
      expect(copies.first['title'], '治疗（第1次）');
      expect(copies.last['minutes'], 30);
    },
  );

  test('custom schedule templates round-trip and ignore broken text', () {
    const items = [
      ScheduleTemplate(
        id: '1',
        name: '透析',
        title: '血液透析',
        place: '肾内科',
        note: '称体重',
        time: '7:00',
        repeat: true,
        everyDays: 2,
        count: 12,
      ),
    ];
    final again = decodeScheduleTemplates(encodeScheduleTemplates(items));
    expect(again.single.name, '透析');
    expect(again.single.title, '血液透析');
    expect(again.single.place, '肾内科');
    expect(again.single.note, '称体重');
    expect(again.single.time, '07:00');
    expect(again.single.repeat, isTrue);
    expect(again.single.everyDays, 2);
    expect(again.single.count, 12);
    expect(decodeScheduleTemplates('nope'), isEmpty);
    expect(decodeScheduleTemplates('[{"id":"","name":"空"}]'), isEmpty);
  });

  test('rainbow lines speak to an ordinary day', () {
    expect(quotes, isNotEmpty);
    const banned = ['治疗', '吃不下', '医生', '不舒服', '症状', '生病', '修复', '患者'];
    for (final line in quotes) {
      expect(line.trim(), isNotEmpty);
      for (final word in banned) {
        expect(line.contains(word), isFalse, reason: line);
      }
    }
    final index = quoteIndex(DateTime.utc(2026, 12, 12), 0);
    expect(quotes[index], isNot(quotes[(index + 1) % quotes.length]));
  });

  test('old medication slots still open and dose stays per tablet', () {
    final slots = medSlotsOf([
      {
        'time': '20:00',
        'meds': ['阿托伐他汀'],
      },
      {
        'time': '8:00',
        'meds': [
          {'name': '氨氯地平', 'dose': '5 mg', 'count': 1},
          {'name': ' 氨氯地平 ', 'dose': '5 mg', 'count': 1},
          {'name': '二甲双胍', 'dose': '0.5g', 'count': '2'},
        ],
      },
    ]);
    expect(slots.map((slot) => slot.time), ['08:00', '20:00']);
    expect(slots.first.meds.map((med) => med.name), ['氨氯地平', '二甲双胍']);
    expect(slots.first.meds.first.count, 2);
    expect(slots.first.meds.first.dose, '5 mg');
    expect(slots.last.meds.single.hasDetail, isFalse);

    final saved = schedulePayload(
      ScheduleInput(
        type: '用药',
        date: '2026-12-13',
        slots: [
          MedSlot('08:00', [
            MedDose('氨氯地平', dose: '5 mg', count: 1),
            MedDose('二甲双胍'),
          ]),
          MedSlot('20:00', [MedDose('氨氯地平', dose: '5 mg', count: 1)]),
        ],
      ),
    );
    final morning = (saved['slots'] as List).first['meds'] as List;
    expect(morning.first, {'name': '氨氯地平', 'dose': '5 mg', 'count': 1});
    expect(morning.last, '二甲双胍');
    expect(tabletCountOf(''), isNull);
    expect(tabletCountOf(0), isNull);
    expect(tabletCountOf('两片'), isNull);
  });

  test(
    'visit medicines follow the schedule and do not invent a daily total',
    () {
      final schedule = rec('reminder', {
        'type': '用药',
        'title': '氨氯地平、阿托伐他汀',
        'date': '2026-12-12',
        'time': '08:00',
        'slots': [
          {
            'time': '08:00',
            'meds': [
              {'name': '氨氯地平', 'dose': '5mg', 'count': 1},
            ],
          },
          {
            'time': '20:00',
            'meds': [
              {'name': '氨氯地平', 'dose': '5mg', 'count': 1},
              {'name': '阿托伐他汀', 'count': 1},
            ],
          },
        ],
      }, 'sched');
      final tomorrow = rec('reminder', {
        ...schedule.data,
        'date': '2026-12-13',
      }, 'sched2');
      final lines = visitMedicines(
        reminders: [schedule, tomorrow],
        meds: [
          rec('med', {'text': '氨氯地平，每天早上一次'}, 'hand'),
          rec('med', {'text': '维生素C'}, 'other'),
        ],
      );
      expect(lines.map((line) => line.text), [
        '氨氯地平，每片 5mg，每天 2 片',
        '阿托伐他汀，每天 1 片',
        '氨氯地平，每天早上一次',
        '维生素C',
      ]);
      expect(lines.first.reminder?.id, 'sched');
      expect(lines.last.manual?.id, 'other');

      final edited = rec('reminder', {
        'type': '用药',
        'date': '2026-12-12',
        'slots': [
          {
            'time': '08:00',
            'meds': [
              {'name': '氨氯地平', 'dose': '10mg', 'count': 1},
            ],
          },
        ],
      }, 'sched');
      expect(
        visitMedicines(reminders: [edited], meds: const []).single.text,
        '氨氯地平，每片 10mg，每天 1 片',
      );
      expect(
        visitMedicines(
          reminders: const [],
          meds: [
            rec('med', {'text': '氨氯地平，每天早上一次'}),
          ],
        ).single.text,
        '氨氯地平，每天早上一次',
      );

      final mixed = rec('reminder', {
        'type': '用药',
        'date': '2026-12-12',
        'slots': [
          {
            'time': '08:00',
            'meds': [
              {'name': '氨氯地平', 'dose': '5mg', 'count': 1},
            ],
          },
          {
            'time': '20:00',
            'meds': [
              {'name': '氨氯地平', 'dose': '10mg'},
            ],
          },
        ],
      });
      expect(
        visitMedicines(reminders: [mixed], meds: const []).single.text,
        '氨氯地平',
      );

      final blank = rec('reminder', {
        'type': '用药',
        'date': '2026-12-11',
        'done': true,
        'slots': [
          {
            'time': '08:00',
            'meds': [
              {'name': '维生素C', 'dose': '100mg', 'count': 1},
            ],
          },
        ],
      });
      final past = rec('reminder', {
        'type': '用药',
        'date': '2026-12-11',
        'slots': [
          {
            'time': '08:00',
            'meds': ['叶酸'],
          },
        ],
      });
      expect(
        visitMedicines(
          reminders: [blank, past],
          meds: [
            rec('med', {'text': '钙片'}),
          ],
        ).map((line) => line.text),
        ['维生素C，每片 100mg，每天 1 片', '叶酸', '钙片'],
      );

      final started = rec('reminder', {
        'type': '用药',
        'date': '2026-12-01',
        'slots': [
          {
            'time': '08:00',
            'meds': [
              {'name': '氨氯地平', 'dose': '5mg', 'count': 1},
            ],
          },
        ],
      }, 'old');
      final again = rec('reminder', {
        'type': '用药',
        'date': '2026-12-20',
        'slots': [
          {
            'time': '08:00',
            'meds': [
              {'name': '氨氯地平', 'dose': '5mg', 'count': 1},
            ],
          },
        ],
      }, 'later');
      final kept = visitMedicines(reminders: [started, again], meds: const []);
      expect(kept, hasLength(1));
      expect(kept.single.text, '氨氯地平，每片 5mg，每天 1 片');
    },
  );

  test('report folder matches names and metadata without reading findings', () {
    final ct = {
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
    };
    expect(reportFolderMatch(ct, 'CT'), isTrue);
    expect(reportFolderMatch(ct, '胸部'), isTrue);
    expect(reportFolderMatch(ct, '华西'), isTrue);
    expect(reportFolderMatch(ct, '12月8'), isTrue);
    expect(reportFolderMatch(ct, '磨玻璃'), isFalse);
    expect(reportFolderMatch(ct, '备注'), isFalse);
    expect(reportFolderMatch(ct, '头颅CT'), isFalse);

    expect(
      reportFolderMatch({'category': '影像', 'title': '头颅磁共振'}, '核磁'),
      isTrue,
    );
    expect(
      reportFolderMatch({'category': '影像', 'title': '头颅磁共振'}, 'MRI'),
      isTrue,
    );
    expect(
      reportFolderMatch({'category': '血常规', 'title': '血常规'}, '血常'),
      isTrue,
    );
    expect(
      reportFolderMatch({'category': '血常规', 'title': '血常规'}, 'cbc'),
      isTrue,
    );
    expect(
      reportFolderMatch({'title': '胸部计算机断层扫描', 'category': '影像'}, 'CT'),
      isTrue,
    );
    expect(
      reportFolderMatch({
        'title': '病理',
        'category': '病理',
        'findings': '鳞状细胞',
      }, '鳞状'),
      isFalse,
    );
    expect(reportFolderMatch({'title': '病理', 'category': '病理'}, '病理'), isTrue);

    final accepted = acceptReportSearchExpansion(
      {
        'related': ['胸部CT', '并不存在的报告'],
        'aliases': ['计算机断层', '报告', '建议手术'],
      },
      ['胸部CT', '血常规'],
    );
    expect(accepted.titles, ['胸部CT']);
    expect(accepted.aliases, ['计算机断层']);
    expect(
      reportFolderMatch(
        {'title': '胸部CT', 'category': '影像'},
        '片子',
        relatedTitles: accepted.titles,
      ),
      isTrue,
    );
    expect(
      reportFolderMatch(
        {'title': '血常规', 'category': '血常规'},
        '片子',
        relatedTitles: accepted.titles,
      ),
      isFalse,
    );
    expect(
      acceptReportSearchExpansion({'error': 'expand_failed'}, ['胸部CT']).titles,
      isEmpty,
    );
  });
}
