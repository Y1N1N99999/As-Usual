import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:as_usual/domain.dart';
import 'package:as_usual/paper.dart';
import 'package:as_usual/visit_prep.dart';

Record rec(String kind, Map<String, dynamic> data, [String id = 'x']) =>
    Record(id, kind, data, 1);

String rel(int days) => day(DateTime.now().add(Duration(days: days)));

void main() {
  test('empty visit pack says there is not enough and does not invent', () {
    final prep = buildVisitPrep(
      reminders: const [],
      docs: const [],
      visits: const [],
      meds: const [],
    );
    expect(prep.thin, isTrue);
    expect(prep.canDraft, isFalse);
    expect(prep.prompts, isEmpty);
    expect(prep.facts, isEmpty);
    expect(prepSectionTitle, '帮我准备这次看病');
    expect(prepDisclaimer, '只整理已经记下的内容，不做判断。');
    expect(prepSectionTitle, isNot(contains('准备清单')));
  });

  test('next visit alone is not enough to draft questions', () {
    final prep = buildVisitPrep(
      reminders: [
        rec('reminder', {
          'type': '复查',
          'date': rel(3),
          'time': '09:30',
          'title': '复查',
        }),
      ],
      docs: const [],
      visits: const [],
      meds: const [],
    );
    expect(prep.thin, isFalse);
    expect(prep.canDraft, isFalse);
    expect(prep.visitSoon, isFalse);
    expect(prep.prompts, isEmpty);
    expect(prep.facts.single.text, contains('下次就诊'));
    expect(prep.facts.single.text, contains('09:30'));
  });

  test('course progress names the next session from stored dates', () {
    final prep = buildVisitPrep(
      reminders: [
        rec('reminder', {'type': '治疗', 'course': '化疗', 'date': rel(-14)}),
        rec('reminder', {'type': '治疗', 'course': '化疗', 'date': rel(7)}),
        rec('reminder', {'type': '治疗', 'course': '化疗', 'date': rel(21)}),
      ],
      docs: const [],
      visits: const [],
      meds: const [],
    );
    final line = prep.facts.single.text;
    expect(line, '化疗：已做 0 次 · 待确认 1 次 · 待进行 2 次。下次 ${monthDay(rel(7))}。');
    expect(prep.materials.single.kind, 'course');
    expect(prep.canDraft, isTrue);
    expect(prep.prompts, isEmpty);
  });

  test('pack report is compared with the previous same indicator', () {
    final prep = buildVisitPrep(
      reminders: const [],
      docs: [
        rec('doc', {
          'in_pack': true,
          'category': '血常规',
          'date': rel(-1),
          'title': '血常规',
          'items': [
            {
              'name': '血红蛋白',
              'value': '114',
              'unit': 'g/L',
              'low': '115',
              'high': '150',
            },
          ],
        }, 'later'),
        rec('doc', {
          'in_pack': false,
          'category': '血常规',
          'date': rel(-30),
          'title': '血常规',
          'items': [
            {
              'name': '血红蛋白',
              'value': '128',
              'unit': 'g/L',
              'low': '115',
              'high': '150',
            },
          ],
        }, 'earlier'),
        rec('doc', {
          'in_pack': true,
          'category': '影像',
          'date': rel(-3),
          'title': '胸部CT',
          'modality': 'CT',
          'site': '胸部',
        }, 'image'),
      ],
      visits: const [],
      meds: const [],
    );
    final change = prep.facts.firstWhere((f) => f.text.contains('血红蛋白'));
    expect(change.text, contains('${monthDay(rel(-1))} 114 g/L'));
    expect(change.text, contains('${monthDay(rel(-30))} 128 g/L'));
    expect(change.text, contains('114 g/L'));
    expect(change.text, contains('128 g/L'));
    expect(change.text, contains('参考'));
    expect(change.text, isNot(contains('比上次低了')));
    expect(change.text, isNot(contains('低于参考范围')));
    expect(change.text, isNot(contains('诊断')));
    expect(change.text, isNot(contains('严重')));
    expect(change.text, isNot(contains('好转')));
    final label = sourceLabels(prep, change.sourceIds);
    expect(label, contains('${monthDay(rel(-1))} 血常规'));
    expect(label, contains('${monthDay(rel(-30))} 血常规'));
    expect(prep.facts.map((f) => f.text).join('\n'), contains('胸部CT'));
    expect(prep.facts.map((f) => f.text).join('\n'), isNot(contains('比上次高了')));
  });

  test('same numbers are not turned into a change', () {
    final prep = buildVisitPrep(
      reminders: const [],
      docs: [
        rec('doc', {
          'in_pack': true,
          'category': '血常规',
          'date': rel(-1),
          'title': '血常规',
          'items': [
            {
              'name': '白细胞计数',
              'value': '4.5',
              'unit': '10^9/L',
              'low': '3.5',
              'high': '9.5',
            },
          ],
        }, 'later'),
        rec('doc', {
          'category': '血常规',
          'date': rel(-20),
          'title': '血常规',
          'items': [
            {
              'name': '白细胞计数',
              'value': '4.5',
              'unit': '10^9/L',
              'low': '3.5',
              'high': '9.5',
            },
          ],
        }, 'earlier'),
      ],
      visits: const [],
      meds: const [],
    );
    expect(prep.facts.map((f) => f.text).join('\n'), isNot(contains('比上次')));
  });

  test('only the latest visit note supplies unfinished items', () {
    final prep = buildVisitPrep(
      reminders: [
        rec('reminder', {'date': rel(3), 'title': '复查血常规', 'done': true}, 'r1'),
      ],
      docs: const [],
      visits: [
        rec('visit', {
          'date': rel(-10),
          'title': '更早的笔记',
          'todos': [
            {'text': '旧的事'},
          ],
        }, 'old'),
        rec('visit', {
          'date': rel(-1),
          'title': '呼吸内科复诊',
          'todos': [
            {'text': '查血常规', 'date': rel(3), 'key': '血常规'},
            {'text': '每天记体温', 'daily': true},
            {'text': '两周后复诊', 'date': rel(14), 'key': '复诊'},
          ],
          'sum': {
            'care': ['这两周别熬夜'],
          },
        }, 'new'),
      ],
      meds: const [],
    );
    final note = prep.facts.single.text;
    expect(note, contains('两周后复诊'));
    expect(note, contains('这两周别熬夜'));
    expect(note, isNot(contains('查血常规')));
    expect(note, isNot(contains('每天记体温')));
    expect(note, isNot(contains('旧的事')));
    expect(prep.materials.single.label, contains('呼吸内科复诊'));
  });

  test('a stored dialogue title shows the date and the note gist', () {
    final prep = buildVisitPrep(
      reminders: const [],
      docs: const [],
      visits: [
        rec('visit', {
          'date': '2026-12-11',
          'title': visitDialogueTitle,
          'todos': [
            {'text': '两周后复诊'},
          ],
          'sum': {
            'care': ['这两周别熬夜'],
          },
        }),
      ],
      meds: const [],
    );
    expect(prep.materials.single.label, '12月11日 这两周别熬夜，两周后复诊');
    expect(prep.materials.single.label, isNot(contains(visitDialogueTitle)));
  });

  test('medication prompt stays gentle and does not repeat the dose', () {
    const written = '止吐药，每天早上 2 片';
    final soon = buildVisitPrep(
      reminders: [
        rec('reminder', {
          'type': '复查',
          'date': rel(1),
          'time': '09:00',
          'title': '复查',
        }),
      ],
      docs: const [],
      visits: const [],
      meds: [
        rec('med', {'text': written}, 'med1'),
      ],
    );
    expect(soon.visitSoon, isTrue);
    expect(soon.facts.map((f) => f.text).join('\n'), contains(written));
    final med = soon.materials.singleWhere((m) => m.kind == 'med');
    expect(med.text, isNot(contains('每天')));
    expect(med.text, isNot(contains('2')));
    expect(med.text, isNot(contains('片')));
    expect(med.label, '就诊包里的「止吐药」');
    expect(soon.prompts, hasLength(1));
    expect(soon.prompts.single.text, '可以问医生：记下的药怎么吃吗？剂量是什么意思吗？');
    expect(soon.prompts.single.text, isNot(contains('每天')));
    expect(soon.prompts.single.text, isNot(contains('2')));
    expect(draftTextAllowed(soon.prompts.single.text), isTrue);
    expect(sourceLabels(soon, soon.prompts.single.sourceIds), contains('止吐药'));

    final later = buildVisitPrep(
      reminders: [
        rec('reminder', {
          'type': '复查',
          'date': rel(3),
          'time': '09:00',
          'title': '复查',
        }),
      ],
      docs: const [],
      visits: const [],
      meds: [
        rec('med', {'text': written}),
      ],
    );
    expect(later.visitSoon, isFalse);
    expect(later.prompts, isEmpty);

    final during = buildVisitPrep(
      reminders: [
        rec('reminder', {
          'type': '复查',
          'date': rel(3),
          'time': '09:00',
          'title': '复查',
        }),
      ],
      docs: const [],
      visits: const [],
      meds: [
        rec('med', {'text': written}),
      ],
      duringVisit: true,
    );
    expect(during.prompts, hasLength(1));
  });

  test('drafts without a real source or with advice are dropped', () {
    final prep = buildVisitPrep(
      reminders: [
        rec('reminder', {
          'type': '复查',
          'date': rel(0),
          'time': '09:00',
          'title': '复查',
        }),
      ],
      docs: const [],
      visits: [
        rec('visit', {
          'date': rel(-1),
          'title': '复诊',
          'todos': [
            {'text': '两周后复诊'},
          ],
        }),
      ],
      meds: [
        rec('med', {'text': '止吐药'}),
      ],
    );
    final batch = filterDrafts({
      'questions': [
        {
          'text': '可以问医生这份记下的事还要不要做吗？',
          'sources': [prep.materials.firstWhere((m) => m.kind == 'note').id],
        },
        {
          'text': '建议挂肿瘤科吗？',
          'sources': [prep.materials.firstWhere((m) => m.kind == 'med').id],
        },
        {
          'text': '这个药每天两片，可以问医生吗？',
          'sources': [prep.materials.firstWhere((m) => m.kind == 'med').id],
        },
        {
          'text': '只看日期能问什么？',
          'sources': [prep.materials.firstWhere((m) => m.kind == 'visit').id],
        },
        {
          'text': '没有出处吗？',
          'sources': ['m99'],
        },
        {
          'text': '可以问医生这个药怎么吃吗？',
          'sources': [prep.materials.firstWhere((m) => m.kind == 'med').id],
        },
      ],
      'prompts': [
        {
          'text': '可以问医生：记下的药怎么吃吗？',
          'sources': [prep.materials.firstWhere((m) => m.kind == 'med').id],
        },
        {
          'text': '可以问医生这份报告吗？',
          'sources': [prep.materials.firstWhere((m) => m.kind == 'visit').id],
        },
        {
          'text': '这严重吗？',
          'sources': [prep.materials.firstWhere((m) => m.kind == 'note').id],
        },
      ],
    }, prep.materials);
    expect(batch.questions.map((q) => q.text), [
      '可以问医生这份记下的事还要不要做吗？',
      '可以问医生这个药怎么吃吗？',
    ]);
    expect(batch.prompts, hasLength(1));
    expect(batch.prompts.single.text, contains('怎么吃'));
    expect(draftTextAllowed('把剂量改成 2 片可以吗？'), isFalse);
    expect(draftTextAllowed('你可以停药吗？'), isFalse);
  });

  testWidgets('empty prep no longer shows the thin-record paragraph', (
    tester,
  ) async {
    final prep = buildVisitPrep(
      reminders: const [],
      docs: const [],
      visits: const [],
      meds: const [],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: paper,
          body: VisitPrepPanel(
            prep: prep,
            questionDrafts: const [],
            modelPrompts: const [],
            drafting: false,
            draftMessage: null,
            canEdit: true,
            onDraft: () {},
            onAdd: (_) {},
          ),
        ),
      ),
    );
    expect(find.text(prepSectionTitle), findsOneWidget);
    expect(find.text(prepDisclaimer), findsOneWidget);
    expect(find.textContaining('记下的还不多'), findsNothing);
    expect(find.textContaining('请看病前核对'), findsNothing);
    expect(find.text(prepNeedMoreMessage), findsNothing);
  });

  testWidgets('prep panel keeps drafts out of the question list until added', (
    tester,
  ) async {
    final prep = buildVisitPrep(
      reminders: [
        rec('reminder', {
          'type': '复查',
          'date': rel(0),
          'time': '09:00',
          'title': '复查',
        }),
      ],
      docs: const [],
      visits: const [],
      meds: [
        rec('med', {'text': '止吐药'}),
      ],
    );
    final added = <String>[];
    var drafted = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: VisitPrepPanel(
            prep: prep,
            questionDrafts: const [
              SourcedLine(text: '可以问医生这个药怎么吃吗？', sourceIds: ['m2']),
            ],
            modelPrompts: const [],
            drafting: false,
            draftMessage: null,
            canEdit: true,
            onDraft: () => drafted++,
            onAdd: added.add,
          ),
        ),
      ),
    );
    expect(find.text(prepSectionTitle), findsOneWidget);
    expect(find.text('准备清单'), findsNothing);
    expect(find.text(prepDraftHold), findsOneWidget);
    expect(find.text('想问医生的问题'), findsNothing);
    final prompt = tester.widget<Text>(find.text('可以问医生：记下的药怎么吃吗？剂量是什么意思吗？'));
    expect(prompt.style?.color, prepFaint);
    expect(added, isEmpty);

    await tester.tap(find.text('加进想问的').last);
    await tester.tap(find.text('帮我起草问题'));
    expect(added, ['可以问医生这个药怎么吃吗？']);
    expect(drafted, 1);
  });

  testWidgets('recording notice does not claim consent was obtained', (
    tester,
  ) async {
    var started = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: RecordingNotice(onStart: () => started++)),
      ),
    );
    expect(find.text(recordingBeforeStart), findsOneWidget);
    expect(find.text(recordingProcessingNote), findsOneWidget);
    expect(find.textContaining('阿里云百炼'), findsOneWidget);
    expect(find.textContaining('中国北京'), findsOneWidget);
    expect(find.textContaining('美国东部'), findsNothing);
    expect(find.textContaining('不在中国大陆'), findsNothing);
    expect(find.text('这段录音是给你自己回去回忆的。'), findsNothing);
    expect(find.textContaining('未经允许'), findsNothing);
    expect(find.textContaining('除非对方允许'), findsNothing);
    expect(find.textContaining('没有替任何人取得同意'), findsNothing);
    expect(find.textContaining('麦克风'), findsNothing);
    expect(find.text('医生同意了，开始录音'), findsNothing);
    expect(find.text('这句重要'), findsNothing);
    await tester.tap(find.text(recordingStartLabel));
    expect(started, 1);
  });
}
