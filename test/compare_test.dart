import 'package:flutter_test/flutter_test.dart';
import 'package:as_usual/compare.dart';
import 'package:as_usual/domain.dart';

Record doc(String id, String date, Map<String, dynamic> data) =>
    Record(id, 'doc', {'date': date, ...data}, 1);

void main() {
  test('lab cards keep units apart and do not invent numbers', () {
    final docs = [
      doc('a', '2026-06-01', {
        'category': '血常规',
        'items': [
          {
            'name': '血红蛋白',
            'value': '108',
            'unit': 'g/L',
            'reference': '115-150',
          },
          {'name': 'CEA', 'value': '<0.1', 'unit': 'ng/mL', 'reference': '<5'},
          {
            'name': '血红蛋白',
            'value': '9.8',
            'unit': 'g/dL',
            'low': '11',
            'high': '16',
          },
        ],
      }),
      doc('b', '2026-12-01', {
        'category': '血常规',
        'items': [
          {
            'name': 'HGB',
            'value': '112',
            'unit': 'g/L',
            'low': '115',
            'high': '150',
          },
          {
            'name': 'HGB',
            'value': '10.1',
            'unit': 'g/dL',
            'low': '11',
            'high': '16',
          },
        ],
      }),
    ];
    final cards = labCompareCards(docs, {'2026-06-01', '2026-12-01'});
    expect(cards.map((c) => '${c.name}|${c.unit}'), [
      '血红蛋白|g/L',
      '血红蛋白|g/dL',
      '癌胚抗原|ng/mL',
    ]);
    expect(cards.first.points.map((p) => p.date), ['2026-06-01', '2026-12-01']);
    expect(cards.first.change, '方法或来源待核对');
    expect(cards.every((c) => c.points.every((p) => p.value != '0.1')), isTrue);

    final recovered = labCompareCards(
      [
        docs.first,
        doc('c', '2026-12-08', {
          'category': '血常规',
          'items': [
            {
              'name': '血红蛋白',
              'value': '128',
              'unit': 'g/L',
              'low': '115',
              'high': '150',
            },
          ],
        }),
      ],
      {'2026-06-01', '2026-12-08'},
    );
    expect(recovered.firstWhere((c) => c.unit == 'g/L').change, '方法或来源待核对');

    final worse = labChangeLabel(
      {'value': '108', 'low': '115', 'high': '150'},
      {'value': '100', 'low': '115', 'high': '150'},
    );
    expect(worse, '方法或来源待核对');
    expect(
      labChangeLabel(
        {'value': '160', 'low': '115', 'high': '150'},
        {'value': '100', 'low': '115', 'high': '150'},
      ),
      '方法或来源待核对',
    );
    expect(
      labChangeLabel(
        {'value': '108', 'low': '115', 'high': '150', 'method': '比色'},
        {'value': '128', 'low': '115', 'high': '150', 'method': '比色'},
      ),
      '',
    );
    expect(labChangeLabel({'value': '阳性'}, {'value': '阴性'}), '两次参考范围不同');
  });

  test(
    'compare groups keep the report type instead of calling everything 血常规',
    () {
      final cards = labCompareCards(
        [
          doc('thy', '2026-12-08', {
            'category': '甲状腺功能',
            'items': [
              {
                'name': '*三碘甲状腺原氨酸(T3)',
                'value': '1.26',
                'unit': 'nmol/L',
                'reference': '1.30-3.10',
                'flag': '↓',
              },
            ],
          }),
          doc('urine', '2026-12-08', {
            'category': '尿常规',
            'items': [
              {
                'name': '*隐血(BLD)',
                'value': '20(1+)',
                'reference': '阴性',
                'flag': '↑',
              },
            ],
          }),
        ],
        {'2026-12-08'},
      );
      expect(cards.map((c) => c.category), ['甲状腺功能', '尿常规']);
      expect(groupLabCards(cards).map((e) => e.key), ['甲状腺功能', '尿常规']);
      expect(groupLabCards(cards).map((e) => e.key), isNot(contains('血常规')));
    },
  );

  test('imaging follow-up stays on the same site and does not look ahead', () {
    final first = doc('old', '2026-06-01', {
      'category': '影像',
      'modality': 'CT',
      'site': '胸部',
      'lesion': '右肺上叶',
      'size1': '8',
      'size2': '6',
      'terms': ['磨玻璃结节'],
    });
    final next = doc('new', '2026-12-01', {
      'category': '影像',
      'modality': 'CT',
      'site': '胸部',
      'follow_up': '3个月后',
      'change_words': '较前缩小',
      'lesions': [
        {
          'location': '右肺上叶尖段',
          'size1': '6',
          'size2': '5',
          'terms': ['磨玻璃结节', '钙化'],
          'note': '较前缩小',
        },
      ],
    });
    final thyroid = doc('thy', '2026-09-01', {
      'category': '影像',
      'modality': '超声',
      'site': '甲状腺',
      'lesion': '左叶',
      'size1': '4',
      'terms': ['结节'],
    });
    final otherLung = doc('left', '2026-08-01', {
      'category': '影像',
      'modality': 'CT',
      'site': '胸部',
      'lesion': '左肺下叶',
      'size1': '9',
      'terms': ['实性结节'],
    });

    final cards = imagingCards(next, [thyroid, otherLung, first, next]);
    expect(cards, hasLength(1));
    expect(cards.single.baseline, isFalse);
    expect(cards.single.earlierDate, '2026-06-01');
    expect(cards.single.currentDate, '2026-12-01');
    expect(cards.single.sizeChange, contains('上次'));
    expect(cards.single.sizeChange, contains('这次'));
    expect(cards.single.sizeChange, isNot(contains('变小')));
    expect(cards.single.termChanges.join(), contains('钙化'));
    expect(cards.single.termChanges.join(), isNot(contains('新出现')));
    expect(cards.single.reportWords, contains('较前缩小'));
    expect(
      cards.single.earlierDate.compareTo(cards.single.currentDate) < 0,
      isTrue,
    );

    final past = imagingCards(first, [first, next, thyroid]);
    expect(past.single.baseline, isTrue);
    expect(past.single.currentDate, '2026-06-01');
    expect(past.single.earlierDate, isEmpty);

    expect(imagingCards(thyroid, [first, next]).single.baseline, isTrue);
    expect(imagingCards(next, [otherLung]).single.baseline, isTrue);
    expect(hasPriorImaging([first], next.data), isTrue);
    expect(hasPriorImaging([thyroid], next.data), isFalse);
    expect(suggestFollowUpDate('3个月后', '2026-01-15'), '2026-04-15');
    expect(suggestFollowUpDate('半年后复查', '2026-10-01'), '2027-04-01');
    expect(suggestFollowUpDate('阴性', '2026-10-01'), isNull);
    expect(locationsCompatible('左肺上叶', '右肺上叶'), isFalse);
    expect(locationsCompatible('左肺上叶', '左肺下叶'), isFalse);
    expect(locationsCompatible('左肺上叶', '左肺上叶尖段'), isTrue);
  });
}
