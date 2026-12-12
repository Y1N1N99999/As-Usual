import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:as_usual/domain.dart';
import 'package:as_usual/visit_note.dart';

Record rec(String kind, Map<String, dynamic> data, [String id = 'x']) =>
    Record(id, kind, data, 1);

void main() {
  test('stored visit becomes stacked cards without invented advice', () {
    final brief = briefVisit(
      title: '呼吸内科复诊',
      lines: const [],
      sum: {
        'judge': ['血常规比上次好'],
        'meds': ['这个药继续吃'],
        'care': [],
      },
      hasTodos: true,
    );
    final layout = layoutVisitNote(
      brief: brief,
      todos: [
        {'text': '两周后来复查', 'date': '2026-12-20', 'type': '复查'},
        {'text': '每天记体温', 'daily': true},
      ],
    );
    expect(layout.title, '呼吸内科复诊');
    expect(layout.overview, '医生说：血常规比上次好。用药：这个药继续吃。要做的事：两周后来复查。');
    expect(layout.heard.map((c) => c.heading), ['医生怎么说', '用药']);
    expect(layout.heard.map((c) => c.status), [
      visitStatusNoted,
      visitStatusNoted,
    ]);
    expect(layout.heard.any((c) => c.heading == '要注意'), isFalse);
    expect(layout.next.map((c) => c.heading), ['要做的事', '下次']);
    expect(layout.next.first.status, visitStatusUnscheduled);
    expect(layout.next.last.bullets.single, '12月20日，两周后来复查');
    expect(layout.keyPoint, '12月20日，两周后来复查');
    expect(layout.keyMarks, ['12月20日', '两周后']);
    expect(layout.overview, isNot(contains('诊断')));
    expect(layout.overview, isNot(contains('毫克')));
    expect(layout.keyPoint, isNot(contains('建议')));
  });

  test('a finished reminder is already on the schedule', () {
    final brief = briefVisit(
      title: '复诊',
      lines: const [],
      sum: const {
        'judge': ['继续观察血常规'],
      },
      hasTodos: true,
    );
    final todo = {'text': '查血常规', 'date': '2026-12-18', 'key': '血常规'};
    final layout = layoutVisitNote(
      brief: brief,
      todos: [todo],
      reminders: [
        rec('reminder', {
          'date': '2026-12-18',
          'title': '复查血常规',
          'done': true,
        }, 'r1'),
      ],
    );
    expect(layout.next.first.status, visitStatusScheduled);
  });

  test('quotes stay as spoken words and empty sections stay empty', () {
    const line = '他说说什么嘛？待会儿我就走了。';
    final stored = {
      'title': '门诊咨询',
      'lines': [
        {'speaker': '0', 'start': 4, 'who': '医生', 'text': line},
      ],
      'marks': [4, '坏标记'],
      'sum': {
        'judge': [],
        'meds': [],
        'care': [],
        'highlights': ['不该再显示的重点'],
      },
      'todos': [
        '不是一条待办',
        {'text': ''},
      ],
    };
    final layout = layoutVisitNote(
      brief: briefOf(stored),
      todos: visitTodos(stored['todos']),
    );
    expect(layout.title, '门诊咨询');
    expect(layout.overview, '医生原话：$line');
    expect(layout.heard.single.heading, '医生怎么说');
    expect(layout.heard.single.status, visitStatusQuote);
    expect(layout.heard.single.note, contains('没有改写'));
    expect(layout.heard.single.bullets.single, contains(line));
    expect(layout.next, isEmpty);
    expect(layout.keyPoint, line);
    expect(layout.gap, contains('没有从原话里再拆开'));
    expect(layout.overview, isNot(contains('血常规')));
    expect(visitTodos(stored['todos']).single['text'], '');
  });

  test('nothing said means no cards and no key sentence', () {
    final layout = layoutVisitNote(
      brief: briefVisit(
        title: '看病笔记',
        date: '2026-12-11',
        lines: const [],
        sum: const {},
        hasTodos: false,
      ),
      todos: const [],
    );
    expect(layout.overview, isEmpty);
    expect(layout.heard, isEmpty);
    expect(layout.next, isEmpty);
    expect(layout.keyPoint, isEmpty);
    expect(layout.title, '12月11日 $visitEmptyGist');
    expect(layout.title, isNot(contains(visitDialogueTitle)));
    expect(layout.gap, contains('没有医生在说明病情'));
  });

  testWidgets('note cards stack on a narrow phone, including large text', (
    tester,
  ) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(320, 900));
    final layout = layoutVisitNote(
      brief: briefVisit(
        title: '呼吸内科复诊',
        lines: const [],
        sum: {
          'judge': ['血常规比上次好'],
          'meds': ['这个药继续吃'],
          'care': ['这两周别熬夜'],
        },
        hasTodos: true,
      ),
      todos: [
        {'text': '两周后来复查', 'date': '2026-12-20'},
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.8)),
          child: child!,
        ),
        home: Scaffold(
          body: ListView(children: [VisitNoteOrganized(layout: layout)]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('呼吸内科复诊'), findsOneWidget);
    expect(find.text(visitNoteNotice), findsOneWidget);
    expect(find.text(visitNoteFooter), findsOneWidget);
    expect(find.text(visitNoteHeard), findsOneWidget);
    expect(find.text(visitNoteNext), findsOneWidget);
    expect(find.textContaining(visitNoteRemember), findsOneWidget);
    expect(find.text('得到大脑 AI 生成'), findsNothing);
    expect(find.text('关键建议'), findsNothing);
    expect(find.text('观察中'), findsNothing);
    expect(find.text('待调整'), findsNothing);
    expect(find.text('这句重要'), findsNothing);

    final said = tester.getTopLeft(find.text('医生怎么说'));
    final meds = tester.getTopLeft(find.text('用药'));
    final care = tester.getTopLeft(find.text('要注意'));
    expect(meds.dy, greaterThan(said.dy));
    expect(care.dy, greaterThan(meds.dy));
    expect((meds.dx - said.dx).abs(), lessThan(8));
    expect((care.dx - said.dx).abs(), lessThan(8));
  });
}
