import 'package:as_usual/compare.dart';
import 'package:as_usual/domain.dart';
import 'package:as_usual/lab_judge.dart';
import 'package:as_usual/recognize_batch.dart';
import 'package:as_usual/rerecognize.dart';
import 'package:flutter_test/flutter_test.dart';

Record doc(String id, String date, Map<String, dynamic> data) =>
    Record(id, 'doc', {'date': date, ...data}, 1, 'm1');

void main() {
  test('01 pending rows stay pending without a range', () {
    expect(itemNeedsReview({'name': '白细胞', 'value': '13'}), isTrue);
    expect(judgeItem({'name': '白细胞', 'value': '13'}).note, contains('参考信息不全'));
  });

  test('02 unknown method does not connect two reports', () {
    expect(
      labsComparable(
        {'value': '12', 'reference': '3-10'},
        {'value': '13', 'reference': '3-10'},
      ),
      isFalse,
    );
    expect(
      labsComparable(
        {'value': '12', 'reference': '3-10', 'method': '酶法'},
        {'value': '13', 'reference': '3-10', 'method': '酶法'},
      ),
      isTrue,
    );
  });

  test('03 same-day candidates are listed instead of guessed', () {
    final docs = [
      doc('am', '2026-02-12', {
        'category': '血常规',
        'hospital': '甲医院',
        'items': [
          {'name': '白细胞', 'value': '5', 'unit': '10^9/L'},
        ],
      }),
      doc('pm', '2026-02-12', {
        'category': '血常规',
        'hospital': '乙医院',
        'items': [
          {'name': '白细胞', 'value': '6', 'unit': '10^9/L'},
        ],
      }),
      doc('now', '2026-02-12', {
        'category': '血常规',
        'hospital': '丙医院',
        'items': [
          {'name': '白细胞', 'value': '7', 'unit': '10^9/L'},
        ],
      }),
    ];
    expect(sameDayPreviousChoices(docs[2], docs).map((d) => d.id), ['am', 'pm']);
    expect(labFollowLine(docs[2], docs), contains('请选择上次'));
    expect(
      labCompareCards(
        docs,
        {'2026-02-12'},
        anchorDocId: 'gone',
      ),
      isEmpty,
    );
  });

  test('05 conflicting page dates stay as candidates', () {
    final merged = mergeRecognizedPages([
      {'page': 1, 'date': '2026-01-12', 'category': '血常规', 'items': []},
      {'page': 2, 'date': '2026-02-12', 'category': '血常规', 'items': []},
    ]);
    expect(merged['date'], '');
    expect(merged['date_status'], 'pending');
    expect(dateCandidateLines(merged), ['第1页：2026-01-12', '第2页：2026-02-12']);
  });

  test('07 page notes and restore snapshot stay available', () {
    final diff = diffRecognized(
      {
        'items': [
          {'name': '白细胞', 'value': '4.1', 'page': 1},
        ],
        'files': [
          {'path': 'a.jpg'},
          {'path': 'b.jpg'},
        ],
      },
      {
        'items': [
          {'name': '白细胞', 'value': '4.2', 'page': 1},
        ],
      },
      notes: const ['第 2 页没认出来，其他页已经放在一起。原件都留着。'],
      pageStatuses: const ['ok', 'failed'],
    );
    expect(diff.pageNotes.first, '已识别 1/2 页，其余保留原记录');
    expect(diff.pageNotes, contains('第 2 页未识别成功，原记录保留'));
  });

  test('08 deleting a middle row keeps later source fields', () {
    final kept = [
      {
        'name': '白细胞',
        'value': '4.1',
        'page': 1,
        'flag': '↑',
        'reference': '3-10',
      },
      {
        'name': '血红蛋白',
        'value': '120',
        'page': 2,
        'flag': '',
        'reference': '115-150',
      },
    ];
    kept.removeAt(0);
    expect(kept.single['page'], 2);
    expect(kept.single['reference'], '115-150');
  });

  test('12 missed course is not counted done', () {
    final missed = Record('c', 'reminder', {
      'course': '化疗',
      'date': '2020-01-01',
      'outcome': 'missed',
    }, 1);
    expect(courseDone(missed), isFalse);
    expect(courseMissed(missed), isTrue);
    expect(coursePending(missed), isFalse);
  });

  test('13 stopped and conflicting medicine texts stay visible', () {
    expect(medicineTextsConflict('降压药', '降压药已停'), isTrue);
    final meds = [
      Record('a', 'med', {'text': '降压药已停', 'status': 'stopped'}, 1),
      Record('b', 'med', {
        'text': '降压药',
        'status': 'active',
        'source_id': 'r1',
        'source_text': '降压药 5mg',
      }, 1),
    ];
    expect(confirmedVisitMedicines(meds).map((m) => m.text), ['降压药']);
    expect(stoppedVisitMedicines(meds).map((m) => m.text), ['降压药已停']);
    expect(
      visitMedicines(reminders: const [], meds: meds).map((m) => m.text),
      ['降压药'],
    );
    expect(
      notStartedVisitMedicines([
        Record('c', 'med', {'text': '下周才吃', 'status': 'not_started'}, 1),
      ]).map((m) => m.text),
      ['下周才吃'],
    );
    expect(
      confirmedVisitMedicines(
        meds,
        reminders: [
          Record('r1', 'reminder', {'title': '降压药 10mg'}, 1),
        ],
      ),
      isEmpty,
    );
  });

  test('13 stopping a scheduled medicine leaves only the stopped history', () {
    final reminder = Record('r1', 'reminder', {
      'type': '用药',
      'title': '氨氯地平',
      'date': '2026-12-12',
      'slots': [
        {
          'time': '08:00',
          'meds': [
            {'name': '氨氯地平', 'dose': '5mg', 'count': 1},
          ],
        },
      ],
    }, 1);
    final stopped = Record('m1', 'med', {
      'text': '氨氯地平，每片 5mg，每天 1 片',
      'status': 'stopped',
      'source_id': 'r1',
      'source_text': '氨氯地平',
    }, 1);
    expect(
      pendingScheduleMedicines(reminders: [reminder], meds: [stopped]),
      isEmpty,
    );
    expect(
      stoppedVisitMedicines([stopped], reminders: [reminder]).map((m) => m.text),
      ['氨氯地平，每片 5mg，每天 1 片'],
    );
    expect(
      confirmedVisitMedicines([stopped], reminders: [reminder]),
      isEmpty,
    );
    final changed = Record('r1', 'reminder', {
      ...reminder.data,
      'title': '氨氯地平',
      'slots': [
        {
          'time': '08:00',
          'meds': [
            {'name': '氨氯地平', 'dose': '10mg', 'count': 1},
          ],
        },
      ],
    }, 2);
    expect(
      pendingScheduleMedicines(reminders: [changed], meds: [stopped]),
      isNotEmpty,
    );
  });

  test('13 two medicines on one schedule keep separate statuses', () {
    final reminder = Record('r2', 'reminder', {
      'type': '用药',
      'title': '氨氯地平、阿托伐他汀',
      'date': '2026-12-12',
      'slots': [
        {
          'time': '08:00',
          'meds': [
            {'name': '氨氯地平', 'dose': '5mg', 'count': 1},
            {'name': '阿托伐他汀', 'dose': '10mg', 'count': 1},
          ],
        },
      ],
    }, 1);
    final stopped = Record('m-stop', 'med', {
      'text': '氨氯地平，每片 5mg，每天 1 片',
      'status': 'stopped',
      'source_id': 'r2',
      'source_name': '氨氯地平',
      'source_text': '氨氯地平，每片 5mg，每天 1 片',
    }, 1);
    final pending = pendingScheduleMedicines(
      reminders: [reminder],
      meds: [stopped],
    );
    expect(pending.map((m) => medicineNameOf(m.text)), ['阿托伐他汀']);
    expect(
      stoppedVisitMedicines([stopped], reminders: [reminder]).map((m) => m.text),
      ['氨氯地平，每片 5mg，每天 1 片'],
    );
    final confirmed = Record('m-active', 'med', {
      'text': pending.single.text,
      'status': 'active',
      'source_id': 'r2',
      'source_name': '阿托伐他汀',
      'source_text': pending.single.text,
    }, 1);
    expect(
      pendingScheduleMedicines(
        reminders: [reminder],
        meds: [stopped, confirmed],
      ),
      isEmpty,
    );
    expect(stopped.data['status'], 'stopped');
    expect(
      medLinkedToSource(
        'r2',
        [stopped, confirmed],
        medicineName: '阿托伐他汀',
      )?.id,
      'm-active',
    );
    expect(
      medLinkedToSource(
        'r2',
        [stopped, confirmed],
        medicineName: '氨氯地平',
      )?.id,
      'm-stop',
    );
  });

  test('14 note reminders keep an empty clock until the user picks one', () {
    expect(
      reminderDate(
        Record('n', 'reminder', {
          'date': '2026-12-02',
          'time': '',
          'from_note': true,
        }, 1),
      ),
      isNull,
    );
  });
}
