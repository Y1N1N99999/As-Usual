import 'package:as_usual/compare.dart';
import 'package:as_usual/domain.dart';
import 'package:as_usual/lab_judge.dart';
import 'package:as_usual/rerecognize.dart';
import 'package:flutter_test/flutter_test.dart';

Record doc(String id, String date, Map<String, dynamic> data) =>
    Record(id, 'doc', {'date': date, ...data}, 1, 'm1');

void main() {
  test('01 missing range stays pending and bounds keep open ends', () {
    expect(judgeItem({'value': '13'}).kind, LabKind.pending);
    expect(computedArrow({'value': '5', 'reference': '<5'}), '↑');
    expect(computedArrow({'value': '5', 'reference': '≤5'}), '');
    expect(computedArrow({'value': '5', 'reference': '>5'}), '↓');
    expect(computedArrow({'value': '5', 'reference': '≥5'}), '');
    expect(
      judgeItem({'value': '5', 'reference': '3-10', 'flag': '↑'}).kind,
      LabKind.conflict,
    );
    expect(judgeItem({'value': '阳性'}).kind, LabKind.qualitative);
  });

  test('02 range change does not invent a down label', () {
    expect(
      labChangeLabel(
        {'value': '12', 'reference': '3-10'},
        {'value': '13', 'reference': '3-12'},
      ),
      '两次参考范围不同',
    );
    expect(
      labChangeLabel(
        {'value': '12', 'reference': '3-10'},
        {'value': '13', 'reference': '3-10'},
      ),
      '方法或来源待核对',
    );
    expect(
      labChangeLabel(
        {'value': '12', 'reference': '3-10', 'method': '酶法'},
        {'value': '13', 'reference': '3-10', 'method': '酶法'},
      ),
      '',
    );
  });

  test('03 history compare anchors on the opened report', () {
    final docs = [
      doc('mar', '2026-03-12', {
        'category': '血常规',
        'items': [
          {'name': '白细胞', 'value': '6', 'unit': '10^9/L', 'reference': '3-10'},
        ],
      }),
      doc('jan', '2026-01-12', {
        'category': '血常规',
        'items': [
          {'name': '白细胞', 'value': '5', 'unit': '10^9/L', 'reference': '3-10'},
        ],
      }),
      doc('feb', '2026-02-12', {
        'category': '血常规',
        'items': [
          {'name': '白细胞', 'value': '12', 'unit': '10^9/L', 'reference': '3-10'},
        ],
      }),
    ];
    expect(labFollowLine(docs[1], docs), '暂无更早的可比报告');
    expect(labFollowLine(docs[2], docs), contains('上次 1月12日'));
    expect(labFollowLine(docs[2], docs), isNot(contains('3月')));
    expect(labFollowLine(docs[0], docs), contains('上次 2月12日'));
  });

  test('05 invalid dates stay pending', () {
    expect(isCalendarDate('2026-02-30'), isFalse);
    expect(isCalendarDate('2024-02-29'), isTrue);
    final data = <String, dynamic>{'date': '2026-02-30'};
    stampExamDate(data, today: '2026-12-24');
    expect(data['date'], '');
    expect(data['date_status'], 'pending');
  });

  test('07 re-recognize keeps unselected manual values', () {
    final original = {
      'items': [
        {'name': '白细胞', 'value': '4.1', 'unit': '', 'manual': true},
        {'name': '血红蛋白', 'value': '120', 'unit': ''},
      ],
      'in_pack': true,
      'files': [
        {'path': 'a.jpg'},
      ],
    };
    final incoming = {
      'items': [
        {'name': '白细胞', 'value': '9.9', 'unit': ''},
        {'name': '血小板', 'value': '200', 'unit': ''},
      ],
    };
    final kept = applyRecognizeSelection(
      original: original,
      incoming: incoming,
      selectedKeys: {},
    );
    expect(
      (kept['items'] as List).firstWhere((m) => m['name'] == '白细胞')['value'],
      '4.1',
    );
    final added = applyRecognizeSelection(
      original: original,
      incoming: incoming,
      selectedKeys: {'血小板||'},
    );
    expect(
      (added['items'] as List).any((m) => m['name'] == '血小板'),
      isTrue,
    );
    expect(added['in_pack'], isTrue);
  });

  test('11 morning slot does not finish the evening slot', () {
    final r = Record('m', 'reminder', {
      'type': '用药',
      'date': '2026-12-24',
      'slots': [
        {'time': '08:00', 'slotId': 'am', 'meds': ['药']},
        {'time': '20:00', 'slotId': 'pm', 'meds': ['药']},
      ],
      'slot_done': {'am': true},
    }, 1);
    expect(isDone(r), isFalse);
    expect(slotDone(r, 'am'), isTrue);
    expect(slotDone(r, 'pm'), isFalse);
    expect(slotDoneCount(r), 1);
  });

  test('12 past unconfirmed course is pending', () {
    final past = Record('c', 'reminder', {
      'course': '化疗',
      'date': '2020-01-01',
    }, 1);
    expect(courseDone(past), isFalse);
    expect(coursePending(past), isTrue);
  });

  test('13 unconfirmed meds stay off the confirmed list', () {
    final meds = [
      Record('a', 'med', {'text': '未来药', 'status': 'pending'}, 1),
      Record('b', 'med', {
        'text': '已确认药',
        'status': 'active',
        'confirmed_on': '2026-05-13',
      }, 1),
    ];
    expect(confirmedVisitMedicines(meds).map((m) => m.text), ['已确认药']);
  });
}
