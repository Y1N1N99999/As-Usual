import 'package:flutter_test/flutter_test.dart';
import 'package:illness_record/domain.dart';

Record rec(String kind, Map<String, dynamic> data, [String id = 'x']) => Record(id, kind, data, 1);
String rel(int days) => day(DateTime.now().add(Duration(days: days)));

void main() {
  test('batch dates cross month safely', () {
    expect(batchDates(DateTime(2026, 1, 31), 21, 3).map(day).toList(), ['2026-01-31', '2026-02-21', '2026-03-14']);
    expect(() => batchDates(DateTime.now(), 0, 3), throwsArgumentError);
  });

  test('qualified and textual values never become chart numbers', () {
    expect(numeric('<0.1'), isNull);
    expect(numeric('阴性'), isNull);
    expect(numeric('0'), 0);
  });

  test('flags come only from the report itself', () {
    expect(abnormal({'value': '4', 'low': '5', 'high': '10'}), '↓');
    expect(abnormal({'value': '4'}), '');
    expect(itemFlag({'value': '±'}), '+');
    expect(itemFlag({'value': '阴性'}), '');
  });

  test('different names for the same indicator are matched, units are not converted', () {
    expect(canonicalId('白细胞计数（WBC）'), 'wbc');
    expect(canonicalId('CA 15-3'), 'ca153');
    expect(canonicalId('某个新指标'), isNull);
    expect(metricKey({'name': 'WBC', 'unit': '10^9/L'}), metricKey({'name': '白细胞计数', 'unit': '×10⁹/L'}));
    expect(metricKey({'name': 'HGB', 'unit': 'g/L'}), isNot(metricKey({'name': 'HGB', 'unit': 'g/dL'})));
  });

  test('plain summary restates results without interpreting them', () {
    final ok = rec('doc', {'category': '血常规', 'items': [{'name': '白细胞', 'value': '4.4', 'low': '3.5', 'high': '9.5'}]});
    expect(plainSummary(ok).first, contains('都在报告写的参考范围内'));
    final low = rec('doc', {'category': '血常规', 'items': [{'name': '血红蛋白', 'value': '114', 'low': '115', 'high': '150'}]});
    expect(plainSummary(low).first, contains('低于参考范围'));
    expect(plainSummary(low).last, contains('请问医生'));
  });

  test('speaks times the way people say them', () {
    expect(clockText('09:00'), '上午9点');
    expect(clockText('14:30'), '下午2点30分');
    expect(clockText(''), '');
    expect(daysText(0), '今天');
    expect(daysText(5), '5 天后');
  });

  test('upcoming and overdue split by today', () {
    final rs = [
      rec('reminder', {'date': rel(3), 'time': '09:00', 'title': 'A'}, 'a'),
      rec('reminder', {'date': rel(-2), 'time': '09:00', 'title': 'B'}, 'b'),
      rec('reminder', {'date': rel(1), 'time': '09:00', 'title': 'C', 'done': true}, 'c'),
    ];
    expect(upcoming(rs).map((r) => r.id), ['a']);
    expect(overdue(rs).map((r) => r.id), ['b']);
  });

  test('visit todos match existing reminders by date and keyword', () {
    final rs = [rec('reminder', {'date': rel(7), 'title': '复查血常规'}, 'r1')];
    expect(findReminder({'date': rel(7), 'key': '血常规'}, rs)?.id, 'r1');
    expect(findReminder({'date': rel(8), 'key': '血常规'}, rs), isNull);
    expect(findReminder({'reminder_id': 'r1'}, rs)?.id, 'r1');
  });

  test('courses group by name and count past dates as done', () {
    final g = courseGroups([
      rec('reminder', {'course': '透析', 'date': rel(-3)}, 'a'),
      rec('reminder', {'course': '透析', 'date': rel(4)}, 'b'),
      rec('reminder', {'date': rel(1)}, 'c'),
    ]);
    expect(g.keys, ['透析']);
    expect(g['透析']!.where(courseDone).length, 1);
  });

  test('invoice summary shows the total', () {
    final r = rec('doc', {'category': '费用票据', 'items': [{'name': '西药费', 'value': '100.00'}, {'name': '合计', 'value': '100.00'}]});
    expect(plainSummary(r).first, contains('合计 100.00 元'));
  });

  test('doctor summary lists what the patient wrote, newest first', () {
    final lines = doctorSummary(
      reminders: [rec('reminder', {'type': '治疗', 'course': '康复理疗', 'date': rel(-10)}, 'c1'), rec('reminder', {'type': '治疗', 'course': '康复理疗', 'date': rel(11)}, 'c2')],
      docs: [rec('doc', {'category': '血常规', 'date': rel(-2), 'items': [{'name': '血红蛋白', 'value': '114', 'low': '115', 'high': '150'}]})],
      notes: [rec('note', {'date': rel(-3), 'time': '10:00', 'text': '早一点', 'temp': 36.8}, 'n1'), rec('note', {'date': rel(-1), 'time': '10:00', 'text': '晚一点'}, 'n2')],
      meds: [rec('med', {'text': '止吐药'})],
      questions: [rec('question', {'text': '能洗头吗', 'done': false})],
    );
    final m = Map.fromEntries(lines);
    expect(m['康复理疗'], startsWith('已做 1 次，共 2 次'));
    expect(m['最近化验'], contains('血红蛋白 114↓'));
    expect(m['最近记下的']!.split('\n').first, contains('晚一点'));
    expect(m['最高体温'], contains('36.8'));
    expect(m['想问的'], '能洗头吗');
  });
}
