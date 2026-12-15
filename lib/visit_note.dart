import 'package:flutter/material.dart';

import 'domain.dart';
import 'paper.dart';
import 'ui_common.dart';

/// 看病笔记整理后的版式：标题、一段概述、分组卡片、底部一句。
/// 只摆已经记下的内容。没有的栏目留空，不补诊断、剂量或病情判断。

const visitNoteNotice = '这是 AI 整理的，可能有错。以医生说的和病历为准。';
const visitNoteFooter = '如常整理，可能有错';
const visitNoteHeard = '这次就诊';
const visitNoteNext = '接下来';
const visitNoteRemember = '先记住';

const visitStatusNoted = '记下了';
const visitStatusQuote = '原话';
const visitStatusScheduled = '已在日程';
const visitStatusUnscheduled = '待加入日程';
const visitStatusJournal = '去记一笔';

const _timeWords = ['两周后', '一周后', '下周', '下个月', '明天', '后天'];

class VisitNoteCardData {
  const VisitNoteCardData({
    required this.kind,
    required this.heading,
    required this.status,
    required this.bullets,
    this.note = '',
    this.todoIndexes = const [],
  });

  final String kind;
  final String heading;
  final String status;
  final List<String> bullets;
  final String note;

  /// 和 [bullets] 对齐，指回 [visitTodos] 的下标。只有「要做的事」使用。
  final List<int> todoIndexes;
}

class VisitNoteLayout {
  const VisitNoteLayout({
    required this.title,
    required this.overview,
    required this.heard,
    required this.next,
    required this.keyPoint,
    required this.keyMarks,
    required this.gap,
  });

  final String title;
  final String overview;
  final List<VisitNoteCardData> heard;
  final List<VisitNoteCardData> next;
  final String keyPoint;
  final List<String> keyMarks;
  final String gap;
}

List<Json> visitTodos(dynamic raw) {
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item is Map) Map<String, dynamic>.from(item),
  ];
}

String _plain(String text) =>
    text.trim().replaceFirst(RegExp(r'[。！？!?]+$'), '');

String _todoText(Json todo) => '${todo['text'] ?? ''}'.trim();

/// 录音里说出了日期，才写成「几月几日，原话」。没有日期就返回空。
String visitFollowLine(Json todo) {
  final text = _todoText(todo);
  final date = '${todo['date'] ?? ''}'.trim();
  if (text.isEmpty || DateTime.tryParse(date) == null) return '';
  final when = monthDay(date);
  if (text.contains(when)) return text;
  return '$when，$text';
}

/// 只标出这句话里已经有的日期或时间词，不另外加字。
List<String> visitTimeMarks(String text) {
  final out = <String>[];
  for (final match in RegExp(r'\d{1,2}月\d{1,2}日').allMatches(text)) {
    final word = match.group(0)!;
    if (!out.contains(word)) out.add(word);
  }
  for (final word in _timeWords) {
    if (text.contains(word) && !out.contains(word)) out.add(word);
  }
  return out;
}

String _todoStatus(
  List<Json> todos,
  List<int> indexes,
  List<Record> reminders,
) {
  var pending = 0;
  var scheduled = 0;
  var daily = 0;
  for (final i in indexes) {
    final todo = todos[i];
    if (todo['daily'] == true) {
      daily++;
      continue;
    }
    if (findReminder(todo, reminders) != null) {
      scheduled++;
    } else {
      pending++;
    }
  }
  if (pending > 0) return visitStatusUnscheduled;
  if (scheduled > 0) return visitStatusScheduled;
  if (daily > 0) return visitStatusJournal;
  return visitStatusNoted;
}

String _overview({
  required List<String> said,
  required bool quotes,
  required List<String> meds,
  required List<String> care,
  required List<String> todoTexts,
}) {
  final parts = <String>[
    if (said.isNotEmpty)
      quotes ? '医生原话：${_plain(said.first)}' : '医生说：${_plain(said.first)}',
    if (meds.isNotEmpty) '用药：${_plain(meds.first)}',
    if (care.isNotEmpty) '要注意：${_plain(care.first)}',
    if (todoTexts.isNotEmpty) '要做的事：${_plain(todoTexts.first)}',
  ];
  if (parts.isEmpty) return '';
  return '${parts.join('。')}。';
}

VisitNoteLayout layoutVisitNote({
  required VisitBrief brief,
  required List<Json> todos,
  List<Record> reminders = const [],
}) {
  final quotes = brief.judge.isEmpty && brief.doctorQuotes.isNotEmpty;
  final said = quotes
      ? [for (final s in brief.doctorQuotes) s.text]
      : brief.judge;
  final todoIndexes = <int>[];
  final todoTexts = <String>[];
  final follow = <String>[];
  for (var i = 0; i < todos.length; i++) {
    final text = _todoText(todos[i]);
    if (text.isEmpty) continue;
    todoIndexes.add(i);
    todoTexts.add(text);
    final line = visitFollowLine(todos[i]);
    if (line.isNotEmpty) follow.add(line);
  }
  final heard = <VisitNoteCardData>[
    if (said.isNotEmpty)
      VisitNoteCardData(
        kind: 'said',
        heading: '医生怎么说',
        status: quotes ? visitStatusQuote : visitStatusNoted,
        bullets: quotes
            ? [
                for (final s in brief.doctorQuotes)
                  '${s.who} ${mmss(s.start)}  ${s.text}',
              ]
            : said,
        note: quotes ? '识别出的原话，没有改写。' : '',
      ),
    if (brief.meds.isNotEmpty)
      VisitNoteCardData(
        kind: 'meds',
        heading: '用药',
        status: visitStatusNoted,
        bullets: brief.meds,
      ),
    if (brief.care.isNotEmpty)
      VisitNoteCardData(
        kind: 'care',
        heading: '要注意',
        status: visitStatusNoted,
        bullets: brief.care,
      ),
  ];
  final next = <VisitNoteCardData>[
    if (todoTexts.isNotEmpty)
      VisitNoteCardData(
        kind: 'todos',
        heading: '要做的事',
        status: _todoStatus(todos, todoIndexes, reminders),
        bullets: todoTexts,
        todoIndexes: todoIndexes,
      ),
    if (follow.isNotEmpty)
      VisitNoteCardData(
        kind: 'follow',
        heading: '下次',
        status: visitStatusNoted,
        bullets: follow,
      ),
  ];
  final keyPoint = follow.isNotEmpty
      ? follow.first
      : todoTexts.isNotEmpty
      ? todoTexts.first
      : brief.care.isNotEmpty
      ? brief.care.first
      : brief.meds.isNotEmpty
      ? brief.meds.first
      : said.isNotEmpty
      ? said.first
      : '';
  return VisitNoteLayout(
    title: brief.title,
    overview: _overview(
      said: said,
      quotes: quotes,
      meds: brief.meds,
      care: brief.care,
      todoTexts: todoTexts,
    ),
    heard: heard,
    next: next,
    keyPoint: keyPoint,
    keyMarks: visitTimeMarks(keyPoint),
    gap: brief.gap,
  );
}

class VisitNoteOrganized extends StatelessWidget {
  const VisitNoteOrganized({
    super.key,
    required this.layout,
    this.meta = '',
    this.todoAction,
  });

  final VisitNoteLayout layout;
  final String meta;
  final Widget? Function(int todoIndex)? todoAction;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (meta.isNotEmpty)
          Text(meta, style: const TextStyle(color: muted, height: 1.4)),
        Text(
          layout.title,
          style: const TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.bold,
            height: 1.3,
            color: ink,
          ),
        ),
        if (layout.overview.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            layout.overview,
            style: const TextStyle(fontSize: 16, height: 1.7, color: ink),
          ),
        ],
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: amberSoft,
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Text(
            visitNoteNotice,
            style: TextStyle(color: amber, height: 1.5),
          ),
        ),
        if (layout.heard.isNotEmpty) ...[
          _section(visitNoteHeard, Icons.notes_outlined),
          for (final card in layout.heard) _card(card),
        ],
        if (layout.next.isNotEmpty) ...[
          _section(visitNoteNext, Icons.flag_outlined),
          for (final card in layout.next) _card(card),
        ],
        if (layout.gap.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            layout.gap,
            style: const TextStyle(fontSize: 15, height: 1.6, color: muted),
          ),
        ],
        if (layout.keyPoint.isNotEmpty) ...[
          const SizedBox(height: 14),
          _keyBar(layout.keyPoint, layout.keyMarks),
        ],
        const SizedBox(height: 8),
        const Align(
          alignment: Alignment.centerRight,
          child: Text(
            visitNoteFooter,
            style: TextStyle(color: muted, fontSize: 12),
          ),
        ),
      ],
    );
  }

  Widget _section(String title, IconData icon) => Padding(
    padding: const EdgeInsets.only(top: 18, bottom: 8),
    child: Row(
      children: [
        Icon(icon, size: 18, color: muted),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
        ),
      ],
    ),
  );

  Widget _card(VisitNoteCardData card) {
    final tone = _tone(card.kind);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: paperLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tone.$2,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(tone.$3, size: 18, color: tone.$1),
              ),
              Text(
                card.heading,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  height: 1.3,
                ),
              ),
              if (card.status.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: tone.$2,
                    borderRadius: BorderRadius.circular(controlRadius),
                  ),
                  child: Text(
                    card.status,
                    style: TextStyle(
                      color: tone.$1,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          if (card.note.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              card.note,
              style: const TextStyle(color: muted, fontSize: 13, height: 1.4),
            ),
          ],
          const SizedBox(height: 8),
          for (var i = 0; i < card.bullets.length; i++) ...[
            Text(
              '· ${card.bullets[i]}',
              style: const TextStyle(fontSize: 16, height: 1.6),
            ),
            if (card.kind == 'todos' &&
                todoAction != null &&
                i < card.todoIndexes.length)
              Align(
                alignment: Alignment.centerLeft,
                child:
                    todoAction!(card.todoIndexes[i]) ?? const SizedBox.shrink(),
              ),
          ],
        ],
      ),
    );
  }

  Widget _keyBar(String text, List<String> marks) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: tealSoft,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.star, color: teal, size: 18),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                const TextSpan(
                  text: '$visitNoteRemember  ',
                  style: TextStyle(fontWeight: FontWeight.w700, color: teal),
                ),
                ..._spans(text, marks),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  List<InlineSpan> _spans(String text, List<String> marks) {
    final base = const TextStyle(fontSize: 16, height: 1.6, color: ink);
    final strong = base.copyWith(color: teal, fontWeight: FontWeight.w700);
    if (marks.isEmpty || text.isEmpty) {
      return [TextSpan(text: text, style: base)];
    }
    final ranges = <(int, int)>[];
    for (final mark in marks) {
      if (mark.isEmpty) continue;
      var start = 0;
      while (start < text.length) {
        final at = text.indexOf(mark, start);
        if (at < 0) break;
        ranges.add((at, at + mark.length));
        start = at + mark.length;
      }
    }
    ranges.sort((a, b) => a.$1.compareTo(b.$1));
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final range in ranges) {
      if (range.$1 < cursor) continue;
      if (range.$1 > cursor) {
        spans.add(
          TextSpan(text: text.substring(cursor, range.$1), style: base),
        );
      }
      spans.add(
        TextSpan(text: text.substring(range.$1, range.$2), style: strong),
      );
      cursor = range.$2;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: base));
    }
    return spans;
  }
}

(Color, Color, IconData) _tone(String kind) => switch (kind) {
  'said' => (teal, tealSoft, Icons.chat_bubble_outline),
  'meds' => (lowBlue, lowSoft, Icons.medication_outlined),
  'care' => (remind, remindSoft, Icons.flag_outlined),
  'todos' => (good, goodSoft, Icons.checklist),
  _ => (pine, tealSoft, Icons.event_outlined),
};
